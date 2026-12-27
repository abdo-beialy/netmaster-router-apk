import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

enum SpeedPhase { idle, ping, download, upload, done, failed }

/// One live update from a running test.
class SpeedProgress {
  final SpeedPhase phase;

  /// Speed right now (download/upload phases).
  final double liveMbps;

  /// 0..1 inside the current phase.
  final double fraction;
  final int? pingMs;
  final int? jitterMs;
  final double? downloadMbps;
  final double? uploadMbps;

  const SpeedProgress({
    this.phase = SpeedPhase.idle,
    this.liveMbps = 0,
    this.fraction = 0,
    this.pingMs,
    this.jitterMs,
    this.downloadMbps,
    this.uploadMbps,
  });

  bool get running => phase == SpeedPhase.ping || phase == SpeedPhase.download || phase == SpeedPhase.upload;
}

/// Turns a byte counter into speeds.
class ThroughputMeter {
  final Duration rampUp;
  final List<(int ms, int bytes)> _samples = [(0, 0)];

  ThroughputMeter({this.rampUp = const Duration(seconds: 2)});

  void add(int elapsedMs, int totalBytes) => _samples.add((elapsedMs, totalBytes));

  static double _mbps((int, int) a, (int, int) b) =>
      b.$1 <= a.$1 ? 0 : (b.$2 - a.$2) * 8 / 1000 / (b.$1 - a.$1);

  /// Speed over the last second: moves with the line without jumping around.
  double get live {
    final last = _samples.last;
    return _mbps(_samples.lastWhere((s) => last.$1 - s.$1 >= 1000, orElse: () => _samples.first), last);
  }

  /// Average after the connections reached full speed. Counting the slow
  /// start is what made short tests report a fraction of the real speed.
  double get result {
    final last = _samples.last;
    final from = _samples.firstWhere((s) => s.$1 >= rampUp.inMilliseconds, orElse: () => _samples.first);
    return _mbps(last.$1 - from.$1 >= 1000 ? from : _samples.first, last);
  }
}

/// Timed multi-connection speed test against Cloudflare's public endpoints.
class SpeedTest {
  final Uri base;
  final Duration downloadTime;
  final Duration uploadTime;
  final Duration rampUp;
  final int streams;

  SpeedTest({
    Uri? base,
    this.downloadTime = const Duration(seconds: 10),
    this.uploadTime = const Duration(seconds: 8),
    this.rampUp = const Duration(seconds: 2),
    this.streams = 6,
  }) : base = base ?? Uri.parse('https://speed.cloudflare.com');

  /// Runs in its own isolate so a fast line cannot freeze the animation.
  Stream<SpeedProgress> run() {
    final port = ReceivePort();
    Isolate? isolate;
    late final StreamController<SpeedProgress> out;
    out = StreamController<SpeedProgress>(
      onListen: () async {
        port.listen((m) {
          if (m is SpeedProgress) {
            out.add(m);
            if (m.phase == SpeedPhase.done || m.phase == SpeedPhase.failed) {
              port.close();
              out.close();
            }
          } else {
            // The isolate exited without a result.
            out.add(const SpeedProgress(phase: SpeedPhase.failed));
            port.close();
            out.close();
          }
        });
        final send = port.sendPort;
        isolate = await Isolate.spawn(_entry, (this, send), errorsAreFatal: false, onExit: send);
        if (out.isClosed) isolate?.kill(priority: Isolate.immediate);
      },
      onCancel: () {
        isolate?.kill(priority: Isolate.immediate);
        port.close();
      },
    );
    return out.stream;
  }

  static Future<void> _entry((SpeedTest, SendPort) args) => args.$1.measure(args.$2.send);

  Future<void> measure(void Function(SpeedProgress) emit) async {
    int? ping, jitter;
    double? down, up;
    try {
      emit(const SpeedProgress(phase: SpeedPhase.ping));
      (ping, jitter) = await _ping();
      down = await _transfer(downloadTime, _downloadLoop, (live, f) => emit(SpeedProgress(
          phase: SpeedPhase.download, liveMbps: live, fraction: f, pingMs: ping, jitterMs: jitter)));
      if (down == null) throw const SocketException('no data received');
      up = await _transfer(uploadTime, _uploadLoop, (live, f) => emit(SpeedProgress(
          phase: SpeedPhase.upload, liveMbps: live, fraction: f, pingMs: ping, jitterMs: jitter, downloadMbps: down)));
      emit(SpeedProgress(
          phase: SpeedPhase.done, fraction: 1, pingMs: ping, jitterMs: jitter, downloadMbps: down, uploadMbps: up));
    } catch (_) {
      emit(SpeedProgress(phase: SpeedPhase.failed, pingMs: ping, jitterMs: jitter, downloadMbps: down));
    }
  }

  HttpClient _client() => HttpClient()
    ..connectionTimeout = const Duration(seconds: 6)
    ..autoUncompress = false;

  /// Round trips on one warm connection, so DNS and TLS are not counted. The
  /// trace page is answered by the nearest edge itself; /__down adds its own
  /// processing time, which would show up as extra ping.
  Future<(int, int)> _ping() async {
    final client = _client();
    try {
      final times = <double>[];
      for (var i = 0; i < 11; i++) {
        // Start once the connection is open, in case it had to be reopened.
        final req = await client.getUrl(base.resolve('/cdn-cgi/trace')).timeout(const Duration(seconds: 6));
        final sw = Stopwatch()..start();
        final res = await req.close().timeout(const Duration(seconds: 6));
        final ms = sw.elapsedMicroseconds / 1000;
        await res.drain<void>();
        if (i > 0 && res.statusCode == 200) times.add(ms);
      }
      if (times.length < 3) throw const SocketException('no ping replies');
      var moves = 0.0;
      for (var i = 1; i < times.length; i++) {
        moves += (times[i] - times[i - 1]).abs();
      }
      final sorted = [...times]..sort();
      return (math.max(1, sorted[sorted.length ~/ 2].round()), (moves / (times.length - 1)).round());
    } finally {
      client.close(force: true);
    }
  }

  Future<double?> _transfer(
    Duration time,
    Future<void> Function(HttpClient, void Function(int bytes), bool Function() stopped) loop,
    void Function(double live, double fraction) report,
  ) async {
    var bytes = 0;
    var stopped = false;
    var alive = streams;
    final meter = ThroughputMeter(rampUp: rampUp);
    final clients = List.generate(streams, (_) => _client());
    final sw = Stopwatch()..start();
    for (final c in clients) {
      unawaited(() async {
        var failures = 0;
        while (!stopped && failures < 4) {
          try {
            await loop(c, (n) => bytes += n, () => stopped);
            failures = 0;
          } catch (_) {
            failures++;
            await Future<void>.delayed(const Duration(milliseconds: 250));
          }
        }
        alive--;
      }());
    }
    // If the server refuses every connection, stop there: idle seconds would
    // drag the average down and show a wrong number.
    while (sw.elapsed < time && alive > 0) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      meter.add(sw.elapsedMilliseconds, bytes);
      report(meter.live, math.min(1, sw.elapsedMilliseconds / time.inMilliseconds));
    }
    stopped = true;
    for (final c in clients) {
      c.close(force: true);
    }
    return bytes == 0 ? null : meter.result;
  }

  Future<void> _downloadLoop(HttpClient c, void Function(int) count, bool Function() stopped) async {
    final res = await (await c.getUrl(base.resolve('/__down?bytes=25000000'))).close();
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
    await for (final chunk in res) {
      if (stopped()) return;
      count(chunk.length);
    }
  }

  static final _payload = () {
    final r = math.Random(7);
    return Uint8List.fromList(List.generate(64 * 1024, (_) => r.nextInt(256)));
  }();

  Future<void> _uploadLoop(HttpClient c, void Function(int) count, bool Function() stopped) async {
    const chunks = 64; // 4 MB per request
    final req = await c.postUrl(base.resolve('/__up'));
    req.done.ignore(); // cut off on purpose when the time is up
    req.headers.contentType = ContentType.binary;
    req.contentLength = chunks * _payload.length;
    for (var i = 0; i < chunks && !stopped(); i++) {
      req.add(_payload);
      await req.flush();
      count(_payload.length);
    }
    final res = await req.close();
    await res.drain<void>();
    if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
  }
}

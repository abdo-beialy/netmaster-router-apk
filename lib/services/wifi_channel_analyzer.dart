import 'dart:math' as math;

import 'package:network_info_plus/network_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wifi_scan/wifi_scan.dart';

class ScannedWifiAp {
  final String ssid;
  final String bssid;
  final int frequencyMhz;

  /// Center channel of the whole block (e.g. 155 for an 80 MHz network).
  final int channel;

  /// The channel set in the router page (e.g. 149 for that same network).
  final int primaryChannel;
  final int channelWidthMhz; // 20, 40, 80, 160
  final int levelDbm;
  final bool is5Ghz;
  final bool isCurrentNetwork;

  const ScannedWifiAp({
    required this.ssid,
    required this.bssid,
    required this.frequencyMhz,
    required this.channel,
    int? primaryChannel,
    this.channelWidthMhz = 20,
    required this.levelDbm,
    required this.is5Ghz,
    this.isCurrentNetwork = false,
  }) : primaryChannel = primaryChannel ?? channel;

  ScannedWifiAp asOwn() => ScannedWifiAp(
      ssid: ssid,
      bssid: bssid,
      frequencyMhz: frequencyMhz,
      channel: channel,
      primaryChannel: primaryChannel,
      channelWidthMhz: channelWidthMhz,
      levelDbm: levelDbm,
      is5Ghz: is5Ghz,
      isCurrentNetwork: true);
}

class ChannelScore {
  final int channel;
  final int networkCount;
  final int interferenceScore; // 0 (empty/best) .. 100 (very crowded)

  const ChannelScore({
    required this.channel,
    required this.networkCount,
    required this.interferenceScore,
  });
}

class ChannelAnalysisReport {
  final List<ScannedWifiAp> networks;
  final List<ChannelScore> channels24;
  final List<ChannelScore> channels5;
  final int bestChannel24;
  final int bestChannel5;
  final int? currentChannel24;
  final int? currentChannel5;

  /// Channels shared with radar: often empty, never suggested first.
  final List<ChannelScore> radar5;
  final String? currentSsid;
  final String? error;

  const ChannelAnalysisReport({
    required this.networks,
    required this.channels24,
    required this.channels5,
    required this.bestChannel24,
    required this.bestChannel5,
    this.currentChannel24,
    this.currentChannel5,
    this.radar5 = const [],
    this.currentSsid,
    this.error,
  });
}

class WifiChannelAnalyzer {
  static const List<int> channels24List = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13];
  static const List<int> preferred24Channels = [1, 6, 11];

  /// 5 GHz channels we recommend. The rest are shared with radar (DFS): the
  /// router may leave them on its own, and many devices cannot see them.
  static const List<int> channels5List = [36, 40, 44, 48, 149, 153, 157, 161];

  /// The first channel of each radar block. 116 to 128 are left out: weather
  /// radar makes a router listen there for ten minutes before it may start.
  static const List<int> radar5List = [52, 100, 132];

  static double blockCenter(int channel, int widthMhz) {
    if (widthMhz >= 80) return channel >= 149 ? 155 : 42.0 + (channel - 36) ~/ 16 * 16;
    if (widthMhz >= 40) {
      final base = channel < 149 ? 36 : 149;
      return base + ((channel - base) ~/ 8) * 8 + 2.0;
    }
    return channel.toDouble();
  }

  /// Converts Wi-Fi center frequency in MHz to standard channel number.
  static int frequencyToChannel(int freqMhz) {
    if (freqMhz == 2484) return 14;
    if (freqMhz >= 2412 && freqMhz <= 2472) {
      return ((freqMhz - 2412) ~/ 5) + 1;
    }
    if (freqMhz >= 5170 && freqMhz <= 5825) {
      return (freqMhz - 5000) ~/ 5;
    }
    return 0;
  }

  static int _mapChannelWidth(WiFiChannelWidth? w) {
    switch (w) {
      case WiFiChannelWidth.mhz40:
        return 40;
      case WiFiChannelWidth.mhz80:
        return 80;
      case WiFiChannelWidth.mhz160:
      case WiFiChannelWidth.mhz80Plus80:
        return 160;
      default:
        return 20;
    }
  }

  /// Runs a real Android Wi-Fi scan around the user and computes channel congestion & best channels.
  static Future<ChannelAnalysisReport> scanAndAnalyze() async {
    final locStatus = await Permission.locationWhenInUse.request();
    if (!locStatus.isGranted) {
      return const ChannelAnalysisReport(
        networks: [],
        channels24: [],
        channels5: [],
        bestChannel24: 1,
        bestChannel5: 36,
        error: 'permission_denied',
      );
    }

    String? currentSsid;
    try {
      final raw = await NetworkInfo().getWifiName();
      if (raw != null && raw.isNotEmpty) {
        currentSsid = raw.replaceAll('"', '');
      }
    } catch (_) {}

    try {
      final canScan = await WiFiScan.instance.canStartScan(askPermissions: true);
      if (canScan == CanStartScan.yes) {
        await WiFiScan.instance.startScan();
      }
      final canGet = await WiFiScan.instance.canGetScannedResults(askPermissions: true);
      if (canGet != CanGetScannedResults.yes) {
        return const ChannelAnalysisReport(
          networks: [],
          channels24: [],
          channels5: [],
          bestChannel24: 1,
          bestChannel5: 36,
          error: 'scan_unavailable',
        );
      }

      final results = await WiFiScan.instance.getScannedResults();
      final aps = results
          .map((ap) {
            final centerFreq = (ap.centerFrequency0 != null && ap.centerFrequency0! > 0)
                ? ap.centerFrequency0!
                : ap.frequency;
            final ch = frequencyToChannel(centerFreq);
            final is5 = ap.frequency >= 5000;
            final cleanSsid = ap.ssid.trim().isEmpty ? '(HiddenSSID)' : ap.ssid.trim();
            return ScannedWifiAp(
              ssid: cleanSsid,
              bssid: ap.bssid,
              frequencyMhz: centerFreq,
              channel: ch,
              primaryChannel: frequencyToChannel(ap.frequency),
              channelWidthMhz: _mapChannelWidth(ap.channelWidth),
              levelDbm: ap.level,
              is5Ghz: is5,
              isCurrentNetwork: currentSsid != null && cleanSsid == currentSsid,
            );
          })
          .where((ap) => ap.channel > 0)
          .toList()
        ..sort((a, b) => b.levelDbm.compareTo(a.levelDbm));

      return analyzeNetworks(aps, currentSsid: currentSsid);
    } catch (_) {
      return const ChannelAnalysisReport(
        networks: [],
        channels24: [],
        channels5: [],
        bestChannel24: 1,
        bestChannel5: 36,
        error: 'scan_failed',
      );
    }
  }

  /// "Home 4G" and "Home-5G" are one router: the name without its band.
  static String _family(String ssid) =>
      ssid.toLowerCase().replaceFirst(RegExp(r'[\s_\-.]*(2\.4|2|4|5)\s*g(hz)?$'), '').trim();

  /// The phone joins one band only, so find the same router on the other one.
  static List<ScannedWifiAp> _markOwn(List<ScannedWifiAp> aps, String? ssid) {
    final family = ssid == null ? '' : _family(ssid);
    if (family.isEmpty) return aps;
    final out = List.of(aps);
    for (final five in [false, true]) {
      if (out.any((a) => a.is5Ghz == five && a.isCurrentNetwork)) continue;
      ScannedWifiAp? own;
      for (final a in out) {
        if (a.is5Ghz == five && _family(a.ssid) == family && (own == null || a.levelDbm > own.levelDbm)) own = a;
      }
      if (own != null) out[out.indexOf(own)] = own.asOwn();
    }
    return out;
  }

  /// Pure deterministic analyzer (unit-testable without Android hardware).
  static ChannelAnalysisReport analyzeNetworks(
    List<ScannedWifiAp> aps, {
    String? currentSsid,
  }) {
    aps = _markOwn(aps, currentSsid);
    final aps24 = aps.where((a) => !a.is5Ghz).toList();
    final aps5 = aps.where((a) => a.is5Ghz).toList();

    // Signal weight: -30 dBm (very strong neighbor) => 35 pts, -90 dBm (far) => 5 pts
    double signalWeight(int dbm) => ((dbm + 100).clamp(5, 70) / 2.0);

    // 2.4 GHz: co-channel + adjacent overlap (±3 channels)
    final scores24 = channels24List.map((ch) {
      double interference = 0;
      int exactCount = 0;
      for (final ap in aps24) {
        if (ap.isCurrentNetwork) continue; // Don't count our own router as interference
        // A 40 MHz neighbor reaches two channels further on each side.
        final dist = math.max(0, (ap.channel - ch).abs() - (ap.channelWidthMhz >= 40 ? 2 : 0));
        if (ap.primaryChannel == ch) exactCount++;
        if (dist <= 3) interference += signalWeight(ap.levelDbm) * (1.0 - dist * 0.25);
      }
      return ChannelScore(
        channel: ch,
        networkCount: exactCount,
        interferenceScore: interference.round().clamp(0, 100),
      );
    }).toList();

    // 5 GHz: our router fills a whole block too, so compare block with block.
    final own5 = aps5.where((a) => a.isCurrentNetwork).firstOrNull;
    final ownWidth = own5?.channelWidthMhz ?? 80;
    ChannelScore score5(int ch) {
      final center = ch == own5?.primaryChannel ? own5!.channel.toDouble() : blockCenter(ch, ownWidth);
      double interference = 0;
      int overlappingCount = 0;
      for (final ap in aps5) {
        if (ap.isCurrentNetwork) continue;
        // Channel numbers are 5 MHz apart: half a block is width / 10.
        if ((ap.channel - center).abs() < (ap.channelWidthMhz + ownWidth) / 10) {
          overlappingCount++;
          interference += signalWeight(ap.levelDbm);
        }
      }
      return ChannelScore(
        channel: ch,
        networkCount: overlappingCount,
        interferenceScore: interference.round().clamp(0, 100),
      );
    }

    final scores5 = ({...channels5List, ?own5?.primaryChannel}.toList()..sort()).map(score5).toList();

    int? cur24;
    int? cur5;
    for (final ap in aps) {
      if (ap.isCurrentNetwork) {
        if (!ap.is5Ghz) cur24 ??= ap.primaryChannel;
        if (ap.is5Ghz) cur5 ??= ap.primaryChannel;
      }
    }

    // If current 2.4 GHz channel already has 0 interference, keep it instead of telling user to move!
    final cur24Score = cur24 != null
        ? scores24.where((s) => s.channel == cur24).map((s) => s.interferenceScore).firstOrNull
        : null;
    final minScore24 = preferred24Channels
        .map((c) => scores24.firstWhere((e) => e.channel == c).interferenceScore)
        .reduce((a, b) => a < b ? a : b);
    final best24 = (cur24 != null && cur24Score != null && cur24Score <= minScore24)
        ? cur24
        : preferred24Channels
            .map((c) => scores24.firstWhere((e) => e.channel == c))
            .firstWhere((e) => e.interferenceScore == minScore24)
            .channel;

    // Keep the current channel when nothing is strictly cleaner: moving
    // for an equal score only disconnects everyone for no gain.
    final minScore5 = scores5.map((e) => e.interferenceScore).reduce((a, b) => a < b ? a : b);
    final cur5Score = cur5 != null
        ? scores5.where((e) => e.channel == cur5).map((e) => e.interferenceScore).firstOrNull
        : null;
    final best5 = (cur5 != null && cur5Score != null && cur5Score <= minScore5)
        ? cur5
        : scores5.firstWhere((e) => e.interferenceScore == minScore5).channel;

    return ChannelAnalysisReport(
      networks: aps,
      channels24: scores24,
      channels5: scores5,
      bestChannel24: best24,
      bestChannel5: best5,
      currentChannel24: cur24,
      currentChannel5: cur5,
      radar5: radar5List.map(score5).toList(),
      currentSsid: currentSsid,
    );
  }
}

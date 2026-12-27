import 'package:network_info_plus/network_info_plus.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:wifi_scan/wifi_scan.dart';

class ScannedWifiAp {
  final String ssid;
  final String bssid;
  final int frequencyMhz;
  final int channel;
  final int channelWidthMhz; // 20, 40, 80, 160
  final int levelDbm;
  final bool is5Ghz;
  final bool isCurrentNetwork;

  const ScannedWifiAp({
    required this.ssid,
    required this.bssid,
    required this.frequencyMhz,
    required this.channel,
    this.channelWidthMhz = 20,
    required this.levelDbm,
    required this.is5Ghz,
    this.isCurrentNetwork = false,
  });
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
    this.currentSsid,
    this.error,
  });
}

class WifiChannelAnalyzer {
  static const List<int> channels24List = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13];
  static const List<int> preferred24Channels = [1, 6, 11];
  static const List<int> channels5List = [36, 40, 44, 48, 52, 56, 60, 64, 100, 104, 108, 112, 116, 120, 124, 128, 132, 136, 140, 144, 149, 153, 157, 161, 165];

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

  /// Pure deterministic analyzer (unit-testable without Android hardware).
  static ChannelAnalysisReport analyzeNetworks(
    List<ScannedWifiAp> aps, {
    String? currentSsid,
  }) {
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
        final dist = (ap.channel - ch).abs();
        if (dist == 0) {
          exactCount++;
          interference += signalWeight(ap.levelDbm);
        } else if (dist <= 3) {
          interference += signalWeight(ap.levelDbm) * (1.0 - dist * 0.25);
        }
      }
      return ChannelScore(
        channel: ch,
        networkCount: exactCount,
        interferenceScore: interference.round().clamp(0, 100),
      );
    }).toList();

    // 5 GHz: account for actual channel bandwidth (20/40/80/160 MHz)!
    // E.g. an 80 MHz AP centered on Ch 42 occupies Ch 36, 40, 44, 48 (half-span = 6 channels).
    int halfSpan5Ghz(int widthMhz) {
      if (widthMhz >= 160) return 14;
      if (widthMhz >= 80) return 6;
      if (widthMhz >= 40) return 2;
      return 0;
    }

    // The router's own channel may be a wide-channel center (e.g. Ch 155
    // for 40/80 MHz) that is not a standard 20 MHz channel in the list.
    // It must still be scored, otherwise the analyzer always tells the
    // user to move off a clean channel it never evaluated.
    int? cur5Early;
    for (final ap in aps5) {
      if (ap.isCurrentNetwork) cur5Early ??= ap.channel;
    }
    final candidateChannels5 = <int>{
      ...channels5List,
      ?cur5Early,
    }.toList()
      ..sort();

    final scores5 = candidateChannels5.map((ch) {
      double interference = 0;
      int overlappingCount = 0;
      for (final ap in aps5) {
        if (ap.isCurrentNetwork) continue;
        final span = halfSpan5Ghz(ap.channelWidthMhz);
        final dist = (ap.channel - ch).abs();
        if (dist <= span) {
          overlappingCount++;
          interference += signalWeight(ap.levelDbm);
        }
      }
      return ChannelScore(
        channel: ch,
        networkCount: overlappingCount,
        interferenceScore: interference.round().clamp(0, 100),
      );
    }).toList();

    int? cur24;
    int? cur5;
    for (final ap in aps) {
      if (ap.isCurrentNetwork) {
        if (!ap.is5Ghz) cur24 ??= ap.channel;
        if (ap.is5Ghz) cur5 ??= ap.channel;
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
      currentSsid: currentSsid,
    );
  }
}

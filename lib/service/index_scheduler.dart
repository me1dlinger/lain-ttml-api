import 'dart:async';

import 'admin_settings.dart';
import 'index_updater.dart';

/// Runs the admin-configured automatic index refresh.
///
/// A plain timer, not cron: the admin page offers "every N hours", which is all
/// a lyric index needs. The schedule is recomputed whenever settings change or
/// a run finishes.
class IndexScheduler {
  IndexScheduler({required this.updater, required this.settingsStore});

  final IndexUpdater updater;
  final AdminSettingsStore settingsStore;

  Timer? _timer;
  DateTime? _nextRunAt;

  /// When the next automatic refresh is due, or null when disabled.
  DateTime? get nextRunAt => _nextRunAt;

  void reschedule() {
    _timer?.cancel();
    _timer = null;
    _nextRunAt = null;
    final settings = settingsStore.settings;
    if (!settings.autoRefresh) {
      return;
    }
    final interval = Duration(hours: settings.intervalHours.clamp(1, 24 * 30));
    final now = DateTime.now();
    var next = settings.lastRunAt?.add(interval);
    if (next == null || !next.isAfter(now)) {
      // Do not hammer the network at startup: give the server a little room.
      next = now.add(const Duration(seconds: 30));
    }
    _nextRunAt = next;
    _timer = Timer(next.difference(now), () async {
      _nextRunAt = null;
      try {
        await updater.refresh();
      } catch (_) {
        // The updater records the failure in its job and settings.
      }
      reschedule();
    });
  }

  void dispose() {
    _timer?.cancel();
    _timer = null;
    _nextRunAt = null;
  }
}

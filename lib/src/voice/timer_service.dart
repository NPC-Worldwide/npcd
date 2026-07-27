/// Lightweight multi-timer service using `dart:async`.
library;

import 'dart:async';

/// An active timer tracked by [TimerService].
class ActiveTimer {
  /// User-supplied label identifying this timer.
  final String label;

  /// When this timer is scheduled to fire.
  final DateTime expiresAt;

  /// The underlying timer handle.
  final Timer _timer;

  ActiveTimer({required this.label, required this.expiresAt, required Timer timer}) : _timer = timer;

  /// Remaining time until the timer fires, or `Duration.zero` if already fired.
  Duration get remaining {
    final remaining = expiresAt.difference(DateTime.now());
    return remaining.isNegative ? Duration.zero : remaining;
  }

  /// Cancel the underlying timer.
  void cancel() {
    _timer.cancel();
  }
}

/// Singleton service for managing simple one-shot timers.
class TimerService {
  static final TimerService _instance = TimerService._internal();

  /// The singleton instance.
  static TimerService get instance => _instance;

  factory TimerService() => _instance;

  TimerService._internal();

  final List<ActiveTimer> _timers = [];

  /// All currently active timers.
  List<ActiveTimer> get activeTimers => List.unmodifiable(_timers);

  /// Start a new one-shot timer.
  ///
  /// If a timer with the same [label] already exists, it is cancelled first.
  void startTimer(
    Duration duration, {
    String? label,
    void Function()? onComplete,
  }) {
    final effectiveLabel = label ?? 'timer_${DateTime.now().millisecondsSinceEpoch}';
    cancelTimer(label: effectiveLabel);

    final expiresAt = DateTime.now().add(duration);
    final timer = Timer(duration, () {
      _timers.removeWhere((t) => t.label == effectiveLabel);
      onComplete?.call();
    });

    _timers.add(ActiveTimer(label: effectiveLabel, expiresAt: expiresAt, timer: timer));
  }

  /// Cancel the timer with the given [label]. If [label] is omitted, all
  /// active timers are cancelled.
  void cancelTimer({String? label}) {
    if (label == null) {
      for (final timer in _timers) {
        timer.cancel();
      }
      _timers.clear();
      return;
    }

    _timers.removeWhere((timer) {
      if (timer.label == label) {
        timer.cancel();
        return true;
      }
      return false;
    });
  }
}

/// App usage guard: enforces per-app launch limits and time limits.
///
/// The guard delegates storage to an [AppLockDatabase] (typically a
/// [DatabaseService] subclass) and notifications to an optional callback,
/// keeping it free of Flutter build-context dependencies.
library;

import '../voice/timer_service.dart';

/// Minimal storage contract needed by [UsageGuard].
///
/// A DatabaseService subclass can implement this interface to add the
/// app-locks and app-usage tables required by the guard.
abstract interface class AppLockDatabase {
  /// Return the stored lock/limit configuration for [appName], or `null`.
  Future<Map<String, dynamic>?> getAppLock(String appName);

  /// Store or update the lock/limit configuration for [appName].
  Future<void> setAppLock(
    String appName, {
    required int maxPerHour,
    required int maxPerDay,
    required int maxMinutes,
    required bool enabled,
  });

  /// Count matching launches of [appName] within the requested window.
  Future<int> countAppLaunches(String appName, {int? hours, int? days});

  /// Record a generic activity event.
  Future<int> addActivity(String action, String details, {String? location});
}

/// Notification callback supplied by the host app.
///
/// [title] and [body] are the notification content to display.
typedef UsageGuardNotifier = Future<void> Function(String title, String body);

/// Enforces per-app usage limits and nudges users to set limits.
class UsageGuard {
  final AppLockDatabase _database;
  final TimerService _timerService;
  final UsageGuardNotifier? _onNotify;
  final int nudgeThreshold;

  /// Create a guard. [database] must implement [AppLockDatabase].
  ///
  /// If [timerService] is omitted, the shared [TimerService.instance] is used.
  /// [onNotify] is called whenever the guard needs to show a notification.
  UsageGuard({
    required AppLockDatabase database,
    TimerService? timerService,
    UsageGuardNotifier? onNotify,
    this.nudgeThreshold = 4,
  })  : _database = database,
        _timerService = timerService ?? TimerService.instance,
        _onNotify = onNotify;

  /// Check whether [appName] is allowed to launch right now.
  ///
  /// Returns `false` when an hourly or daily launch limit is exceeded.
  /// When [maxMinutes] is configured, a time-limit timer is started on success.
  Future<bool> canLaunch(String appName) async {
    try {
      final lockConfig = await _database.getAppLock(appName);

      if (lockConfig == null || (lockConfig['enabled'] ?? 0) != 1) {
        return true;
      }

      final maxPerHour = (lockConfig['max_per_hour'] as int?) ?? 10;
      final maxPerDay = (lockConfig['max_per_day'] as int?) ?? 50;
      final maxMinutes = (lockConfig['max_minutes'] as int?) ?? 0;

      final hourCount = await _database.countAppLaunches(appName, hours: 1);
      final dayCount = await _database.countAppLaunches(appName, days: 1);

      if (hourCount >= maxPerHour) {
        await _database.addActivity(
          'App Launch Blocked',
          '$appName — hourly limit $maxPerHour',
        );
        await _onNotify?.call(
          'Launch blocked',
          'Hourly limit reached for $appName ($maxPerHour launches/hour).',
        );
        return false;
      }

      if (dayCount >= maxPerDay) {
        await _database.addActivity(
          'App Launch Blocked',
          '$appName — daily limit $maxPerDay',
        );
        await _onNotify?.call(
          'Launch blocked',
          'Daily limit reached for $appName ($maxPerDay launches/day).',
        );
        return false;
      }

      if (maxMinutes > 0) {
        _startAppTimeLimit(appName, maxMinutes);
      }

      return true;
    } catch (e) {
      // Fail-closed: if we cannot verify limits, block the launch.
      await _onNotify?.call(
        'Guard check failed',
        'Could not verify limits for $appName. Launch blocked for safety.',
      );
      return false;
    }
  }

  /// Record an app launch and trigger a nudge if usage looks high.
  Future<void> recordLaunch(String appName) async {
    await _database.addActivity('App Launch', appName);
    await _checkAndNudgeForLimits(appName);
  }

  /// Set a usage limit for [appName].
  Future<void> setLimit(
    String appName, {
    int maxPerHour = 10,
    int maxDay = 50,
    int maxMinutes = 0,
    bool enabled = true,
  }) async {
    await _database.setAppLock(
      appName,
      maxPerHour: maxPerHour,
      maxPerDay: maxDay,
      maxMinutes: maxMinutes,
      enabled: enabled,
    );
  }

  /// Return the stored limit configuration for [appName], or `null`.
  Future<Map<String, dynamic>?> getLimit(String appName) async {
    return _database.getAppLock(appName);
  }

  void _startAppTimeLimit(String appName, int maxMinutes) {
    _timerService.cancelTimer(label: 'time_limit_$appName');

    _onNotify?.call(
      'Time limit active',
      'You have $maxMinutes minutes for $appName. Use it wisely!',
    );

    _timerService.startTimer(
      Duration(minutes: maxMinutes),
      label: 'time_limit_$appName',
      onComplete: () async {
        await _onNotify?.call(
          "Time's up!",
          '$appName: Your $maxMinutes minutes are up. Consider closing the app.',
        );
        await _database.addActivity('Time Limit', '$appName exceeded $maxMinutes minutes');
      },
    );
  }

  Future<void> _checkAndNudgeForLimits(String appName) async {
    try {
      final lockConfig = await _database.getAppLock(appName);
      if (lockConfig != null && (lockConfig['enabled'] ?? 0) == 1) {
        return;
      }

      final hourCount = await _database.countAppLaunches(appName, hours: 1);
      if (hourCount >= nudgeThreshold) {
        await _database.addActivity(
          'Limit Nudge',
          '$appName — $hourCount launches this hour',
        );
        await _onNotify?.call(
          'Mindful moment',
          "You've opened $appName $hourCount times this hour. Consider setting a limit?",
        );
      }
    } catch (e) {
      // Nudges are best-effort; failures are not fatal.
    }
  }
}

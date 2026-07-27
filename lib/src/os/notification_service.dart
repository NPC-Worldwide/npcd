/// Local notification helper wrapping `flutter_local_notifications`.
library;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';

export 'package:flutter_local_notifications/flutter_local_notifications.dart'
    show Importance, Priority;

/// Singleton service for displaying local notifications.
class NotificationService {
  static final NotificationService _instance = NotificationService._internal();

  /// The singleton instance.
  static NotificationService get instance => _instance;

  factory NotificationService() => _instance;

  NotificationService._internal();

  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;
  String _defaultChannelId = 'npc_default';
  String _defaultChannelName = 'NPC';
  String _defaultChannelDescription = 'NPC notifications';

  /// Whether the plugin has been initialized.
  bool get isInitialized => _initialized;

  /// Initialize the notification plugin and create the default channel.
  ///
  /// Call this once, typically from your `main()` function.
  Future<void> initialize({
    String defaultChannelId = 'npc_default',
    String defaultChannelName = 'NPC',
    String defaultChannelDescription = 'NPC notifications',
  }) async {
    if (_initialized) return;

    _defaultChannelId = defaultChannelId;
    _defaultChannelName = defaultChannelName;
    _defaultChannelDescription = defaultChannelDescription;

    const androidSettings = AndroidInitializationSettings('@mipmap/ic_launcher');
    const initSettings = InitializationSettings(android: androidSettings);

    await _plugin.initialize(initSettings);

    final androidPlugin = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidPlugin?.createNotificationChannel(
      AndroidNotificationChannel(
        _defaultChannelId,
        _defaultChannelName,
        description: _defaultChannelDescription,
        importance: Importance.defaultImportance,
      ),
    );

    _initialized = true;
  }

  /// Show a local notification.
  ///
  /// [id] should be unique per notification. If [channelId] is omitted,
  /// the default channel created during [initialize] is used.
  Future<void> show({
    required int id,
    required String title,
    required String body,
    String? channelId,
    bool playSound = true,
    Importance importance = Importance.defaultImportance,
  }) async {
    final effectiveChannelId = channelId ?? _defaultChannelId;
    final effectiveChannelName = _defaultChannelName;
    final effectiveChannelDescription = _defaultChannelDescription;

    final androidDetails = AndroidNotificationDetails(
      effectiveChannelId,
      effectiveChannelName,
      channelDescription: effectiveChannelDescription,
      importance: importance,
      priority: importance == Importance.high ? Priority.high : Priority.defaultPriority,
      playSound: playSound,
    );

    final notificationDetails = NotificationDetails(android: androidDetails);

    await _plugin.show(id, title, body, notificationDetails);
  }
}

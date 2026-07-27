/// System settings launcher.
library;

import 'dart:io';

import 'package:android_intent_plus/android_intent.dart';
import 'package:url_launcher/url_launcher.dart';

/// Service for opening system settings panels.
class SettingsService {
  static final SettingsService _instance = SettingsService._internal();

  /// The singleton instance.
  static SettingsService get instance => _instance;

  factory SettingsService() => _instance;

  SettingsService._internal();

  /// Open the named system settings panel.
  ///
  /// Supported Android panels include: `wifi`, `display`, `sound`, `battery`,
  /// `apps`, `bluetooth`, `location`, `security`, `storage`, `data_usage`, `home`.
  ///
  /// Supported iOS panels include: `wifi`, `display`, `sound`, `battery`,
  /// `bluetooth`, `location`, `security`, `storage`.
  Future<bool> openSettingsPanel(String panel) async {
    final lowerPanel = panel.toLowerCase();

    if (Platform.isAndroid) {
      final map = <String, String>{
        'wifi': 'android.settings.WIFI_SETTINGS',
        'display': 'android.settings.DISPLAY_SETTINGS',
        'sound': 'android.settings.SOUND_SETTINGS',
        'battery': 'android.settings.BATTERY_SAVER_SETTINGS',
        'apps': 'android.settings.APPLICATION_SETTINGS',
        'bluetooth': 'android.settings.BLUETOOTH_SETTINGS',
        'location': 'android.settings.LOCATION_SOURCE_SETTINGS',
        'security': 'android.settings.SECURITY_SETTINGS',
        'storage': 'android.settings.INTERNAL_STORAGE_SETTINGS',
        'data_usage': 'android.settings.DATA_USAGE_SETTINGS',
        'home': 'android.settings.HOME_SETTINGS',
      };
      final action = map[lowerPanel];
      if (action == null) return false;
      try {
        await AndroidIntent(action: action).launch();
        return true;
      } catch (e) {
        return false;
      }
    }

    final map = <String, String>{
      'wifi': 'App-prefs://WIFI',
      'display': 'App-prefs://DISPLAY',
      'sound': 'App-prefs://Sounds',
      'battery': 'App-prefs://BATTERY_USAGE',
      'bluetooth': 'App-prefs://Bluetooth',
      'location': 'App-prefs://LOCATION',
      'security': 'App-prefs://PASSCODE',
      'storage': 'App-prefs://STORAGE',
    };
    final url = map[lowerPanel];
    if (url == null) return false;

    try {
      final uri = Uri.parse(url);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
        return true;
      }
    } catch (e) {
      return false;
    }
    return false;
  }
}

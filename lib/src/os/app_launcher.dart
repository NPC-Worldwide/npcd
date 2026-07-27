/// Cross-platform app launcher and URL helper.
///
/// On Android this uses `installed_apps` to find and start installed packages.
/// On iOS this falls back to well-known URL schemes via `url_launcher`.
library;

import 'dart:io';

import 'package:installed_apps/app_info.dart';
import 'package:installed_apps/installed_apps.dart';
import 'package:url_launcher/url_launcher.dart';

/// High-level helper for launching apps and URLs on mobile.
class AppLauncher {
  static final AppLauncher _instance = AppLauncher._internal();

  /// The singleton instance.
  static AppLauncher get instance => _instance;

  factory AppLauncher() => _instance;

  AppLauncher._internal();

  /// Return installed apps. On Android this queries the package manager;
  /// on iOS this always returns an empty list.
  Future<List<AppInfo>> getInstalledApps({
    bool excludeSystem = false,
    bool withIcon = true,
  }) async {
    if (Platform.isAndroid) {
      return InstalledApps.getInstalledApps(excludeSystem, withIcon);
    }
    return [];
  }

  /// Find the best installed app matching [query] on Android.
  ///
  /// Returns `null` if no match reaches the minimum score threshold.
  Future<AppInfo?> findBestAppMatch(String query) async {
    if (!Platform.isAndroid) return null;

    final lowerQuery = query.toLowerCase().trim();
    if (lowerQuery.isEmpty) return null;

    final apps = await getInstalledApps(excludeSystem: false, withIcon: true);
    AppInfo? bestMatch;
    var bestScore = 0;

    for (final app in apps) {
      final name = app.name.toLowerCase();
      final package = app.packageName.toLowerCase();
      var score = 0;

      if (name == lowerQuery) {
        score = 100;
      } else if (name.startsWith(lowerQuery)) {
        score = 90;
      } else if (name.contains(' $lowerQuery') ||
          name.contains('$lowerQuery ') ||
          name.contains('-$lowerQuery') ||
          name.contains('$lowerQuery-')) {
        score = 80;
      } else if (name.contains(lowerQuery)) {
        score = 70;
      } else if (package.contains('.$lowerQuery') || package == lowerQuery) {
        score = 60;
      } else if (package.contains(lowerQuery)) {
        score = 50;
      }

      if (score > bestScore) {
        bestScore = score;
        bestMatch = app;
      }
    }

    return bestMatch != null && bestScore >= 50 ? bestMatch : null;
  }

  /// Launch an Android app by package name. Returns `true` on success.
  Future<bool> launchApp(String packageName) async {
    if (!Platform.isAndroid) return false;
    try {
      await InstalledApps.startApp(packageName);
      return true;
    } catch (e) {
      return false;
    }
  }

  /// Open a URL. If the primary [url] cannot be opened and a [fallbackUrl]
  /// is supplied, the fallback is attempted with [LaunchMode.externalApplication].
  Future<bool> openUrl(String url, {String? fallbackUrl}) async {
    try {
      final uri = Uri.parse(url);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
        return true;
      }
    } catch (e) {
      // Ignore and try fallback below.
    }

    if (fallbackUrl != null) {
      try {
        final fallbackUri = Uri.parse(fallbackUrl);
        await launchUrl(fallbackUri, mode: LaunchMode.externalApplication);
        return true;
      } catch (e) {
        return false;
      }
    }

    return false;
  }

  /// Launch an app by keyword.
  ///
  /// On Android this searches installed apps and starts the best match.
  /// On iOS this maps the keyword to a known URL scheme.
  Future<bool> launchByKeyword(String keyword) async {
    if (Platform.isAndroid) {
      final match = await findBestAppMatch(keyword);
      if (match != null) {
        return launchApp(match.packageName);
      }
      return false;
    }

    final scheme = _iosSchemeForKeyword(keyword.toLowerCase());
    if (scheme != null) {
      return openUrl(scheme);
    }
    return false;
  }

  String? _iosSchemeForKeyword(String query) {
    final map = <String, String>{
      'music': 'music://',
      'spotify': 'spotify://',
      'messages': 'sms:',
      'message': 'sms:',
      'sms': 'sms:',
      'text': 'sms:',
      'whatsapp': 'whatsapp://',
      'telegram': 'tg://',
      'messenger': 'fb-messenger://',
      'signal': 'sgnl://',
      'discord': 'discord://',
      'slack': 'slack://',
      'phone': 'tel:',
      'call': 'tel:',
      'dialer': 'tel:',
      'maps': 'maps://',
      'map': 'maps://',
      'navigation': 'maps://',
      'directions': 'maps://',
      'google maps': 'comgooglemaps://',
      'waze': 'waze://',
      'wallet': 'shoebox://',
      'apple wallet': 'shoebox://',
      'venmo': 'venmo://',
      'cash app': 'cashme://',
      'cashapp': 'cashme://',
      'paypal': 'paypal://',
      'facebook': 'fb://',
      'instagram': 'instagram://',
      'twitter': 'twitter://',
      'x': 'twitter://',
      'tiktok': 'snssdk1233://',
      'snapchat': 'snapchat://',
      'linkedin': 'linkedin://',
      'reddit': 'reddit://',
      'settings': 'App-prefs://',
      'mail': 'mailto:',
      'email': 'mailto:',
      'safari': 'x-web-search://',
      'browser': 'x-web-search://',
      'calendar': 'calshow://',
      'notes': 'mobilenotes://',
      'reminders': 'x-apple-reminderkit://',
      'photos': 'photos-redirect://',
      'facetime': 'facetime://',
      'youtube': 'youtube://',
      'netflix': 'nflx://',
      'amazon': 'com.amazon.mobile.shopping://',
      'uber': 'uber://',
      'lyft': 'lyft://',
      'camera': 'photos-redirect://',
    };

    for (final entry in map.entries) {
      if (query == entry.key ||
          query.contains(entry.key) ||
          entry.key.contains(query)) {
        return entry.value;
      }
    }
    return null;
  }
}

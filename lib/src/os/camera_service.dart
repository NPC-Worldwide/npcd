/// Camera app launcher.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:installed_apps/installed_apps.dart';
import 'package:android_intent_plus/android_intent.dart';

/// Service for opening the device camera app.
class CameraService {
  static final CameraService _instance = CameraService._internal();

  /// The singleton instance.
  static CameraService get instance => _instance;

  factory CameraService() => _instance;

  CameraService._internal();

  /// Try to open the camera app.
  ///
  /// On Android this tries media capture intents, common OEM camera packages,
  /// then any installed app with "camera" in its name.
  /// On iOS this falls back to `photos-redirect://` because the Camera app
  /// cannot be launched directly.
  Future<bool> openCamera() async {
    if (Platform.isAndroid) {
      // Standard image-capture intent is the most reliable fallback.
      try {
        await AndroidIntent(action: 'android.media.action.IMAGE_CAPTURE').launch();
        return true;
      } catch (e) {
        debugPrint('IMAGE_CAPTURE intent failed: $e');
      }

      const commonCameraPackages = [
        'com.google.android.GoogleCamera',
        'com.android.camera',
        'com.google.android.apps.camera',
        'com.sec.android.app.camera',
        'com.oneplus.camera',
        'com.huawei.camera',
        'com.motorola.camera',
        'com.sonyericsson.android.camera',
      ];

      for (final package in commonCameraPackages) {
        try {
          final info = await InstalledApps.getAppInfo(package, null);
          if (info != null) {
            await InstalledApps.startApp(package);
            return true;
          }
        } catch (_) {
          // Try the next package.
        }
      }

      try {
        final allApps = await InstalledApps.getInstalledApps(false, false);
        final anyCameraApp = allApps.firstWhere(
          (app) =>
              app.name.toLowerCase().contains('camera') &&
              !app.name.toLowerCase().contains('gallery') &&
              !app.name.toLowerCase().contains('photos'),
        );
        await InstalledApps.startApp(anyCameraApp.packageName);
        return true;
      } catch (_) {
        // Fall through.
      }

      return false;
    }

    // iOS cannot launch the Camera app directly.
    return false;
  }
}

/// Maps app launcher.
library;

import 'dart:io';

import 'package:installed_apps/installed_apps.dart';
import 'package:url_launcher/url_launcher.dart';

/// Service for opening the default maps app.
class MapsService {
  static final MapsService _instance = MapsService._internal();

  /// The singleton instance.
  static MapsService get instance => _instance;

  factory MapsService() => _instance;

  MapsService._internal();

  /// Open maps with an optional [query] or coordinates.
  ///
  /// On Android this tries the Google Maps package, then a geo intent.
  /// On iOS this uses `maps://`.
  Future<bool> openMaps({String? query, double? lat, double? lng}) async {
    if (Platform.isAndroid) {
      try {
        final info = await InstalledApps.getAppInfo('com.google.android.apps.maps', null);
        if (info != null) {
          await InstalledApps.startApp('com.google.android.apps.maps');
          return true;
        }
      } catch (_) {
        // Fall through to geo intent.
      }

      final geoUri = _buildGeoUri(query: query, lat: lat, lng: lng);
      if (await _tryLaunchUrl(geoUri.toString())) {
        return true;
      }
      return false;
    }

    final mapsUri = _buildAppleMapsUri(query: query);
    return _tryLaunchUrl(mapsUri.toString());
  }

  Uri _buildGeoUri({String? query, double? lat, double? lng}) {
    if (lat != null && lng != null) {
      return Uri.parse('geo:$lat,$lng?q=$lat,$lng');
    }
    return Uri.parse('geo:0,0?q=${Uri.encodeComponent(query ?? '')}');
  }

  Uri _buildAppleMapsUri({String? query}) {
    return Uri.parse('maps://?q=${Uri.encodeComponent(query ?? '')}');
  }

  Future<bool> _tryLaunchUrl(String urlString) async {
    try {
      final uri = Uri.parse(urlString);
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
        return true;
      }
    } catch (_) {
      // Ignore.
    }
    return false;
  }
}

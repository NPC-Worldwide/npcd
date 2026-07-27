/// Phone dialer and SMS helpers.
library;

import 'package:url_launcher/url_launcher.dart';

/// Service for opening the phone dialer and SMS composer.
class PhoneService {
  static final PhoneService _instance = PhoneService._internal();

  /// The singleton instance.
  static PhoneService get instance => _instance;

  factory PhoneService() => _instance;

  PhoneService._internal();

  /// Open the dialer with the given [number].
  Future<bool> dial(String number) async {
    if (number.trim().isEmpty) return false;
    final uri = Uri.parse('tel:$number');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
      return true;
    }
    return false;
  }

  /// Open the SMS composer for [number] with an optional [body].
  Future<bool> sendSms(String number, {String body = ''}) async {
    if (number.trim().isEmpty) return false;
    final uri = Uri.parse('sms:$number?body=${Uri.encodeComponent(body)}');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri);
      return true;
    }
    return false;
  }
}

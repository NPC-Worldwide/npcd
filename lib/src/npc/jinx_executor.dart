/// Executes jinx steps whose engine is `dart`/`flutter` by dispatching to a
/// registry of named handlers.
///
/// Host apps can register their own handlers via [registerHandler]. The default
/// registry covers common mobile OS primitives exposed by `npcd`.
library;

import 'dart:io';

import 'jinx_models.dart';
import '../os/app_launcher.dart';
import '../os/phone_service.dart';
import '../os/camera_service.dart';
import '../os/maps_service.dart';
import '../os/settings_service.dart';
import '../voice/timer_service.dart';

/// Signature for a jinx handler.
///
/// [code] is the fully interpolated step code. [params] contains the named
/// jinx inputs. The handler should return a human-readable result string.
typedef JinxHandler = Future<String> Function(
  String code,
  Map<String, String> params,
);

/// Executes jinxes using Dart/Flutter engines.
class JinxExecutor {
  static final JinxExecutor _instance = JinxExecutor._internal();

  /// The singleton instance.
  static JinxExecutor get instance => _instance;

  factory JinxExecutor() => _instance;

  JinxExecutor._internal() {
    _registerDefaultHandlers();
  }

  final Map<String, JinxHandler> _handlers = {};

  /// Register a handler for a given function name.
  ///
  /// The [name] is matched against the interpolated step code (e.g. a step
  /// calling `speak({{ text }})` is dispatched to the handler registered for
  /// `"speak"`).
  void registerHandler(String name, JinxHandler handler) {
    _handlers[name] = handler;
  }

  /// Remove a previously registered handler.
  void unregisterHandler(String name) {
    _handlers.remove(name);
  }

  /// Execute a jinx definition with the provided parameters.
  Future<String> execute(JinxDefinition jinx, Map<String, String> params) async {
    final buffer = StringBuffer();
    for (final step in jinx.steps) {
      final interpolated = _interpolate(step.code, params);
      final result = await _runEngine(step.engine, interpolated, params);
      buffer.writeln(result);
    }
    return buffer.toString().trim();
  }

  String _interpolate(String template, Map<String, String> params) {
    var result = template;
    params.forEach((key, value) {
      result = result.replaceAll('{{ $key }}', value);
      result = result.replaceAll('{{$key}}', value);
      result = result.replaceAll('{{{ $key }}}', value);
      result = result.replaceAll('{{{$key}}}', value);
    });
    return result;
  }

  Future<String> _runEngine(
    String engine,
    String code,
    Map<String, String> params,
  ) async {
    switch (engine.toLowerCase()) {
      case 'dart':
      case 'flutter':
        return _runDartEngine(code, params);
      case 'bash':
        if (Platform.isAndroid) {
          return 'bash engine is not supported on mobile. Use the dart engine for phone operations.';
        }
        return 'bash engine is not available on ${Platform.operatingSystem}';
      default:
        return 'Unknown engine: $engine';
    }
  }

  Future<String> _runDartEngine(String code, Map<String, String> params) async {
    // Dispatch to the first registered handler whose name appears in the code.
    for (final entry in _handlers.entries) {
      if (code.contains(entry.key)) {
        return entry.value(code, params);
      }
    }
    return 'Dart engine could not dispatch: $code';
  }

  void _registerDefaultHandlers() {
    // App launcher
    registerHandler('openApp', (code, params) async {
      final appName = params['app_name'] ?? '';
      if (appName.isEmpty) return 'Error: app_name is empty';
      final ok = await AppLauncher.instance.launchByKeyword(appName);
      return ok ? 'Opened $appName' : 'Could not open "$appName"';
    });

    registerHandler('getInstalledApps', (code, params) async {
      final apps = await AppLauncher.instance.getInstalledApps();
      final names = apps.map((a) => a.name).toList()..sort();
      if (names.length > 40) {
        return '${names.length} apps installed. First 40:\n${names.take(40).join("\n")}\n...and ${names.length - 40} more.';
      }
      return '${names.length} apps installed:\n${names.join("\n")}';
    });

    // Settings
    registerHandler('launchSettings', (code, params) async {
      final setting = params['setting'] ?? '';
      final ok = await SettingsService.instance.openSettingsPanel(setting);
      return ok ? 'Opened $setting settings' : 'Could not open "$setting" settings';
    });

    // Camera
    registerHandler('openCamera', (code, params) async {
      final ok = await CameraService.instance.openCamera();
      return ok ? 'Opened camera' : 'Could not open camera';
    });

    // Maps
    registerHandler('openMaps', (code, params) async {
      final query = params['query'];
      final ok = await MapsService.instance.openMaps(query: query);
      return ok ? 'Opened maps' : 'Could not open maps';
    });

    // Phone
    registerHandler('dialNumber', (code, params) async {
      final number = params['number'] ?? '';
      if (number.isEmpty) return 'Error: number is empty';
      final ok = await PhoneService.instance.dial(number);
      return ok ? 'Opened dialer with $number' : 'Could not open dialer';
    });

    registerHandler('sendSms', (code, params) async {
      final number = params['number'] ?? '';
      final message = params['message'] ?? '';
      if (number.isEmpty) return 'Error: number is empty';
      final ok = await PhoneService.instance.sendSms(number, body: message);
      return ok ? 'Opened SMS composer to $number' : 'Could not open SMS composer';
    });

    // Timer
    registerHandler('startTimer', (code, params) async {
      final minutes = int.tryParse(params['minutes'] ?? '') ?? 0;
      final seconds = int.tryParse(params['seconds'] ?? '') ?? 0;
      final label = params['label'];
      final total = Duration(minutes: minutes) + Duration(seconds: seconds);
      if (total.inSeconds <= 0) return 'Error: timer duration must be > 0 seconds';
      TimerService.instance.startTimer(
        total,
        label: label ?? '${minutes}m timer',
        onComplete: () {
          // Host apps can observe TimerService.activeTimers or add a listener.
        },
      );
      return 'Started ${label ?? "timer"} for ${total.inMinutes}m ${total.inSeconds % 60}s';
    });

    // Time
    registerHandler('getCurrentTime', (code, params) async {
      return 'Current time: ${DateTime.now().toLocal()}';
    });
  }
}

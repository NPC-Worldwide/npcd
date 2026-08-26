/// Generic high-level NPC service for Flutter apps using `npcrs`.
///
/// Manages the NPC kernel lifecycle and provides methods to interact with NPC
/// agents through the Rust FFI layer.
library;

import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:path_provider/path_provider.dart';

import 'npcrs_bindings.dart';

/// Represents an NPC agent in the team.
class NpcInfo {
  final String name;
  final String? primaryDirective;
  final String? model;
  final String? provider;
  final String? asciiArt;
  final List<String> jinxNames;

  NpcInfo({
    required this.name,
    this.primaryDirective,
    this.model,
    this.provider,
    this.asciiArt,
    this.jinxNames = const [],
  });

  factory NpcInfo.fromJson(Map<String, dynamic> json) {
    return NpcInfo(
      name: json['name'] ?? 'unknown',
      primaryDirective: json['primary_directive'],
      model: json['model'],
      provider: json['provider'],
      asciiArt: json['ascii_art'],
      jinxNames: (json['jinx_names'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          [],
    );
  }
}

/// Signature for creating a default NPC team when the requested directory
/// does not exist.
typedef NpcTeamBuilder = Future<void> Function(String teamDir);

/// Generic NPC service — manages the kernel, team, and agent interactions.
class NpcService {
  static final NpcService instance = NpcService._internal();

  factory NpcService() => instance;

  NpcService._internal();

  NpcrsBindings? _bindings;
  Pointer<NpcTeam>? _team;
  Pointer<NpcShell>? _shell;

  bool _isInitialized = false;
  String? _teamDir;
  String? lastError;

  // Cached team info
  List<String> _npcNames = [];
  List<String> _jinxNames = [];
  String _currentNpc = '';
  String _teamContext = '';

  bool get isInitialized => _isInitialized;
  List<String> get npcNames => _npcNames;
  List<String> get jinxNames => _jinxNames;
  String get currentNpc => _currentNpc;
  String get teamContext => _teamContext;

  /// Initialize the NPC kernel with a team directory.
  ///
  /// [teamDir] is the directory containing `.npc`, `.jinx`, and optionally `.ctx`
  /// files. If omitted, the service looks for `npc_team` under the app documents
  /// directory. When that directory is missing and [defaultTeamBuilder] is
  /// provided, the builder is called to create it.
  Future<bool> initialize({
    String? teamDir,
    NpcTeamBuilder? defaultTeamBuilder,
  }) async {
    try {
      _bindings = NpcrsBindings();

      if (teamDir != null) {
        _teamDir = teamDir;
      } else {
        final docs = await getApplicationDocumentsDirectory();
        final defaultDir = Directory('${docs.path}/npc_team');
        if (await defaultDir.exists()) {
          _teamDir = defaultDir.path;
        } else if (defaultTeamBuilder != null) {
          await defaultTeamBuilder(defaultDir.path);
          _teamDir = defaultDir.path;
        } else {
          lastError = 'No team directory found at ${defaultDir.path}';
          return false;
        }
      }

      final teamDirPtr = _teamDir!.toNativeUtf8();
      _team = _bindings!.teamLoad(teamDirPtr);
      calloc.free(teamDirPtr);

      if (_team == null || _team == nullptr) {
        lastError = 'Failed to load team from $_teamDir';
        return false;
      }

      _npcNames = _readStringList(_bindings!.teamNpcNames(_team!));
      _jinxNames = _readStringList(_bindings!.teamJinxNames(_team!));
      _teamContext = _readAndFreeString(_bindings!.teamContext(_team!));

      final dbPath = await _getDbPath();
      final dbPathPtr = dbPath.toNativeUtf8();
      _shell = _bindings!.shellCreate(_team!, dbPathPtr);
      calloc.free(dbPathPtr);

      if (_shell == null || _shell == nullptr) {
        lastError = 'Failed to create shell state';
        return false;
      }

      if (_npcNames.isNotEmpty) {
        _currentNpc = _npcNames.first;
      }

      _isInitialized = true;
      lastError = null;
      return true;
    } catch (e) {
      lastError = 'NPC initialization error: $e';
      return false;
    }
  }

  /// Send a command to the current NPC and get a response.
  Future<String> sendCommand(String input) async {
    if (!_isInitialized || _shell == null) {
      return 'NPC kernel not initialized. Call initialize() first.';
    }

    try {
      final inputPtr = input.toNativeUtf8();
      final resultPtr = _bindings!.shellProcessCommand(_shell!, inputPtr);
      calloc.free(inputPtr);

      final result = _readAndFreeString(resultPtr);
      return result;
    } catch (e) {
      return 'Error: $e';
    }
  }

  /// One agent turn with the team's jinxes compiled into native tools.
  ///
  /// Returns the decoded FFI payload: `content` (final text, when present),
  /// `tool_calls` (list of `{id, name, arguments}`), or `error`.
  /// [enabledJinxes] limits which jinxes are offered; null/empty offers all.
  Map<String, dynamic> sendCommandTools(
    String input, {
    List<String>? enabledJinxes,
  }) {
    if (!_isInitialized || _shell == null) {
      return {'error': 'NPC kernel not initialized. Call initialize() first.'};
    }
    try {
      final inputPtr = input.toNativeUtf8();
      final enabledPtr = jsonEncode(enabledJinxes ?? const []).toNativeUtf8();
      final resultPtr =
          _bindings!.shellProcessCommandTools(_shell!, inputPtr, enabledPtr);
      calloc.free(inputPtr);
      calloc.free(enabledPtr);
      final jsonStr = _readAndFreeString(resultPtr);
      return jsonDecode(jsonStr) as Map<String, dynamic>;
    } catch (e) {
      return {'error': 'Error: $e'};
    }
  }

  /// Continue the turn by feeding executed tool results back into npcrs.
  ///
  /// [results] are `[{'id': toolCallId, 'name': jinxName, 'result': output}]`.
  Map<String, dynamic> continueWithToolResults(
    List<Map<String, String>> results, {
    List<String>? enabledJinxes,
  }) {
    if (!_isInitialized || _shell == null) {
      return {'error': 'NPC kernel not initialized. Call initialize() first.'};
    }
    try {
      final resultsPtr = jsonEncode(results).toNativeUtf8();
      final enabledPtr = jsonEncode(enabledJinxes ?? const []).toNativeUtf8();
      final resultPtr =
          _bindings!.shellPushToolResults(_shell!, resultsPtr, enabledPtr);
      calloc.free(resultsPtr);
      calloc.free(enabledPtr);
      final jsonStr = _readAndFreeString(resultPtr);
      return jsonDecode(jsonStr) as Map<String, dynamic>;
    } catch (e) {
      return {'error': 'Error: $e'};
    }
  }

  /// Like [sendCommandTools] but runs the blocking FFI call (which includes
  /// full local-model inference inside npcrs) on a worker isolate so the UI
  /// isolate stays responsive. Without this, a long inference on the main
  /// thread triggers an Android ANR and the process gets killed mid-turn,
  /// losing the response.
  Future<Map<String, dynamic>> sendCommandToolsAsync(
    String input, {
    List<String>? enabledJinxes,
  }) {
    if (!_isInitialized || _shell == null) {
      return Future.value(
          {'error': 'NPC kernel not initialized. Call initialize() first.'});
    }
    final shellAddr = _shell!.address;
    final enabledJson = jsonEncode(enabledJinxes ?? const []);
    return Isolate.run(() => _blockingToolTurn(shellAddr, input, enabledJson));
  }

  /// Async counterpart of [continueWithToolResults]; see [sendCommandToolsAsync].
  Future<Map<String, dynamic>> continueWithToolResultsAsync(
    List<Map<String, String>> results, {
    List<String>? enabledJinxes,
  }) {
    if (!_isInitialized || _shell == null) {
      return Future.value(
          {'error': 'NPC kernel not initialized. Call initialize() first.'});
    }
    final shellAddr = _shell!.address;
    final resultsJson = jsonEncode(results);
    final enabledJson = jsonEncode(enabledJinxes ?? const []);
    return Isolate.run(
        () => _blockingToolResults(shellAddr, resultsJson, enabledJson));
  }

  /// Worker-isolate body for [sendCommandToolsAsync].
  ///
  /// The library is already loaded in the process, so opening it here returns
  /// the same loaded library, and the shell pointer address refers to the
  /// same Rust state. Calls must be sequential (no concurrent tool turns).
  static Map<String, dynamic> _blockingToolTurn(
      int shellAddr, String input, String enabledJson) {
    try {
      final bindings = NpcrsBindings();
      final shell = Pointer<Void>.fromAddress(shellAddr);
      final inputPtr = input.toNativeUtf8();
      final enabledPtr = enabledJson.toNativeUtf8();
      final resultPtr =
          bindings.shellProcessCommandTools(shell, inputPtr, enabledPtr);
      calloc.free(inputPtr);
      calloc.free(enabledPtr);
      if (resultPtr == nullptr) return {'error': 'null result from npcrs'};
      final jsonStr = resultPtr.toDartString();
      bindings.freeString(resultPtr);
      return jsonDecode(jsonStr) as Map<String, dynamic>;
    } catch (e) {
      return {'error': 'Error: $e'};
    }
  }

  /// Worker-isolate body for [continueWithToolResultsAsync].
  static Map<String, dynamic> _blockingToolResults(
      int shellAddr, String resultsJson, String enabledJson) {
    try {
      final bindings = NpcrsBindings();
      final shell = Pointer<Void>.fromAddress(shellAddr);
      final resultsPtr = resultsJson.toNativeUtf8();
      final enabledPtr = enabledJson.toNativeUtf8();
      final resultPtr =
          bindings.shellPushToolResults(shell, resultsPtr, enabledPtr);
      calloc.free(resultsPtr);
      calloc.free(enabledPtr);
      if (resultPtr == nullptr) return {'error': 'null result from npcrs'};
      final jsonStr = resultPtr.toDartString();
      bindings.freeString(resultPtr);
      return jsonDecode(jsonStr) as Map<String, dynamic>;
    } catch (e) {
      return {'error': 'Error: $e'};
    }
  }

  /// Clear the tool-calling conversation history held by npcrs.
  void clearToolHistory() {
    if (_shell == null || _bindings == null) return;
    _bindings!.shellClearMessages(_shell!);
  }

  /// Ask npcrs to stop any in-flight local inference at the next token. The
  /// blocking turn call on the worker isolate then returns promptly with its
  /// partial output. Safe to call when nothing is running.
  void cancelInference() {
    if (_bindings == null) return;
    _bindings!.cancelInference();
  }

  /// Switch to a different NPC.
  Future<String> switchNpc(String npcName) async {
    if (!_npcNames.contains(npcName)) {
      return 'NPC "$npcName" not found. Available: ${_npcNames.join(", ")}';
    }
    final result = await sendCommand('/switch $npcName');
    _currentNpc = npcName;
    return result;
  }

  /// Delegate a command to a specific NPC without switching.
  Future<String> delegateTo(String npcName, String command) async {
    return sendCommand('@$npcName $command');
  }

  /// Get kernel stats.
  Future<String> getStats() async => sendCommand('/stats');

  /// List running processes.
  Future<String> listProcesses() async => sendCommand('/ps');

  /// Get help text.
  Future<String> getHelp() async => sendCommand('/help');

  /// Set the model and provider for the current shell.
  void setModel(String model, String provider) {
    if (_shell == null || _bindings == null) return;
    final modelPtr = model.toNativeUtf8();
    final providerPtr = provider.toNativeUtf8();
    _bindings!.shellSetModel(_shell!, modelPtr, providerPtr);
    calloc.free(modelPtr);
    calloc.free(providerPtr);
  }

  /// Set an API key as an environment variable for the process.
  void setApiKey(String keyName, String keyValue) {
    if (_bindings == null) return;
    final namePtr = keyName.toNativeUtf8();
    final valuePtr = keyValue.toNativeUtf8();
    _bindings!.setApiKey(namePtr, valuePtr);
    calloc.free(namePtr);
    calloc.free(valuePtr);
  }

  /// Configure for local GGUF model inference.
  void useLocalModel(String ggufPath) => setModel(ggufPath, 'llamacpp');

  /// Configure for Ollama (local server).
  void useOllama(String model) => setModel(model, 'ollama');

  /// Configure for OpenAI.
  void useOpenAI(String model, String apiKey) {
    setApiKey('OPENAI_API_KEY', apiKey);
    setModel(model, 'openai');
  }

  /// Configure for Anthropic.
  void useAnthropic(String model, String apiKey) {
    setApiKey('ANTHROPIC_API_KEY', apiKey);
    setModel(model, 'anthropic');
  }

  /// Configure for Gemini.
  void useGemini(String model, String apiKey) {
    setApiKey('GOOGLE_API_KEY', apiKey);
    setModel(model, 'gemini');
  }

  /// Load NPC info from a `.npc` file.
  NpcInfo? loadNpcInfo(String path) {
    if (_bindings == null) return null;

    final pathPtr = path.toNativeUtf8();
    final npcPtr = _bindings!.npcLoad(pathPtr);
    calloc.free(pathPtr);

    if (npcPtr == nullptr) return null;

    final jsonStr = _readAndFreeString(_bindings!.npcToJson(npcPtr));
    _bindings!.npcFree(npcPtr);

    try {
      final json = jsonDecode(jsonStr) as Map<String, dynamic>;
      return NpcInfo.fromJson(json);
    } catch (e) {
      return null;
    }
  }

  /// Cleanup resources.
  void dispose() {
    if (_shell != null && _shell != nullptr) {
      _bindings?.shellFree(_shell!);
      _shell = null;
    }
    if (_team != null && _team != nullptr) {
      _bindings?.teamFree(_team!);
      _team = null;
    }
    _isInitialized = false;
    _npcNames = [];
    _jinxNames = [];
    _currentNpc = '';
  }

  String _readAndFreeString(Pointer<Utf8> ptr) {
    if (ptr == nullptr) return '';
    final str = ptr.toDartString();
    _bindings!.freeString(ptr);
    return str;
  }

  List<String> _readStringList(Pointer<Utf8> ptr) {
    final jsonStr = _readAndFreeString(ptr);
    if (jsonStr.isEmpty || jsonStr == '[]') return [];
    try {
      return (jsonDecode(jsonStr) as List<dynamic>)
          .map((e) => e.toString())
          .toList();
    } catch (e) {
      return [];
    }
  }

  Future<String> _getDbPath() async {
    final docs = await getApplicationDocumentsDirectory();
    return '${docs.path}/npcsh_history.db';
  }
}

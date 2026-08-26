/// Low-level dart:ffi bindings to libnpcrs.
///
/// These map 1:1 to the C-ABI exports in npcrs/src/ffi/mod.rs.
/// Don't use these directly — use [NpcService] instead.
library;

import 'dart:ffi';
import 'dart:io';
import 'package:ffi/ffi.dart';

// ── Type aliases for opaque pointers ──

/// Opaque handle to a Team in Rust.
typedef NpcTeam = Void;

/// Opaque handle to an Npc in Rust.
typedef NpcAgent = Void;

/// Opaque handle to a ShellState in Rust.
typedef NpcShell = Void;

// ── Native function signatures (C types) ──

// String management
typedef NpcFreeStringNative = Void Function(Pointer<Utf8>);
typedef NpcFreeStringDart = void Function(Pointer<Utf8>);

// Team
typedef NpcTeamLoadNative = Pointer<NpcTeam> Function(Pointer<Utf8>);
typedef NpcTeamLoadDart = Pointer<NpcTeam> Function(Pointer<Utf8>);

typedef NpcTeamFreeNative = Void Function(Pointer<NpcTeam>);
typedef NpcTeamFreeDart = void Function(Pointer<NpcTeam>);

typedef NpcTeamNpcCountNative = Uint32 Function(Pointer<NpcTeam>);
typedef NpcTeamNpcCountDart = int Function(Pointer<NpcTeam>);

typedef NpcTeamNpcNamesNative = Pointer<Utf8> Function(Pointer<NpcTeam>);
typedef NpcTeamNpcNamesDart = Pointer<Utf8> Function(Pointer<NpcTeam>);

typedef NpcTeamJinxNamesNative = Pointer<Utf8> Function(Pointer<NpcTeam>);
typedef NpcTeamJinxNamesDart = Pointer<Utf8> Function(Pointer<NpcTeam>);

typedef NpcTeamContextNative = Pointer<Utf8> Function(Pointer<NpcTeam>);
typedef NpcTeamContextDart = Pointer<Utf8> Function(Pointer<NpcTeam>);

// NPC
typedef NpcNpcLoadNative = Pointer<NpcAgent> Function(Pointer<Utf8>);
typedef NpcNpcLoadDart = Pointer<NpcAgent> Function(Pointer<Utf8>);

typedef NpcNpcFreeNative = Void Function(Pointer<NpcAgent>);
typedef NpcNpcFreeDart = void Function(Pointer<NpcAgent>);

typedef NpcNpcNameNative = Pointer<Utf8> Function(Pointer<NpcAgent>);
typedef NpcNpcNameDart = Pointer<Utf8> Function(Pointer<NpcAgent>);

typedef NpcNpcSystemPromptNative = Pointer<Utf8> Function(
    Pointer<NpcAgent>, Pointer<Utf8>);
typedef NpcNpcSystemPromptDart = Pointer<Utf8> Function(
    Pointer<NpcAgent>, Pointer<Utf8>);

typedef NpcNpcToJsonNative = Pointer<Utf8> Function(Pointer<NpcAgent>);
typedef NpcNpcToJsonDart = Pointer<Utf8> Function(Pointer<NpcAgent>);

// Shell
typedef NpcShellCreateNative = Pointer<NpcShell> Function(
    Pointer<NpcTeam>, Pointer<Utf8>);
typedef NpcShellCreateDart = Pointer<NpcShell> Function(
    Pointer<NpcTeam>, Pointer<Utf8>);

typedef NpcShellFreeNative = Void Function(Pointer<NpcShell>);
typedef NpcShellFreeDart = void Function(Pointer<NpcShell>);

typedef NpcShellProcessCommandNative = Pointer<Utf8> Function(
    Pointer<NpcShell>, Pointer<Utf8>);
typedef NpcShellProcessCommandDart = Pointer<Utf8> Function(
    Pointer<NpcShell>, Pointer<Utf8>);

// Shell model/provider config
typedef NpcShellSetModelNative = Void Function(
    Pointer<NpcShell>, Pointer<Utf8>, Pointer<Utf8>);
typedef NpcShellSetModelDart = void Function(
    Pointer<NpcShell>, Pointer<Utf8>, Pointer<Utf8>);

// Tool-calling turn loop
typedef NpcShellProcessCommandToolsNative = Pointer<Utf8> Function(
    Pointer<NpcShell>, Pointer<Utf8>, Pointer<Utf8>);
typedef NpcShellProcessCommandToolsDart = Pointer<Utf8> Function(
    Pointer<NpcShell>, Pointer<Utf8>, Pointer<Utf8>);

typedef NpcShellPushToolResultsNative = Pointer<Utf8> Function(
    Pointer<NpcShell>, Pointer<Utf8>, Pointer<Utf8>);
typedef NpcShellPushToolResultsDart = Pointer<Utf8> Function(
    Pointer<NpcShell>, Pointer<Utf8>, Pointer<Utf8>);

typedef NpcShellClearMessagesNative = Void Function(Pointer<NpcShell>);
typedef NpcShellClearMessagesDart = void Function(Pointer<NpcShell>);

// Inference cancellation
typedef NpcCancelInferenceNative = Void Function();
typedef NpcCancelInferenceDart = void Function();

// API key management
typedef NpcSetApiKeyNative = Void Function(Pointer<Utf8>, Pointer<Utf8>);
typedef NpcSetApiKeyDart = void Function(Pointer<Utf8>, Pointer<Utf8>);

/// Bindings to the Rust `npcrs` shared library.
class NpcrsBindings {
  late final DynamicLibrary _lib;

  // String management
  late final NpcFreeStringDart freeString;

  // Team
  late final NpcTeamLoadDart teamLoad;
  late final NpcTeamFreeDart teamFree;
  late final NpcTeamNpcCountDart teamNpcCount;
  late final NpcTeamNpcNamesDart teamNpcNames;
  late final NpcTeamJinxNamesDart teamJinxNames;
  late final NpcTeamContextDart teamContext;

  // NPC
  late final NpcNpcLoadDart npcLoad;
  late final NpcNpcFreeDart npcFree;
  late final NpcNpcNameDart npcName;
  late final NpcNpcSystemPromptDart npcSystemPrompt;
  late final NpcNpcToJsonDart npcToJson;

  // Shell
  late final NpcShellCreateDart shellCreate;
  late final NpcShellFreeDart shellFree;
  late final NpcShellProcessCommandDart shellProcessCommand;
  late final NpcShellSetModelDart shellSetModel;
  late final NpcSetApiKeyDart setApiKey;

  // Tool-calling turn loop
  late final NpcShellProcessCommandToolsDart shellProcessCommandTools;
  late final NpcShellPushToolResultsDart shellPushToolResults;
  late final NpcShellClearMessagesDart shellClearMessages;

  // Inference cancellation
  late final NpcCancelInferenceDart cancelInference;

  NpcrsBindings({DynamicLibrary? library}) {
    _lib = library ?? _loadLibrary();
    _bindAll();
  }

  static DynamicLibrary _loadLibrary() {
    if (Platform.isAndroid) {
      return DynamicLibrary.open('libnpcrs.so');
    } else if (Platform.isIOS) {
      return DynamicLibrary.process();
    } else if (Platform.isLinux) {
      return DynamicLibrary.open('libnpcrs.so');
    } else if (Platform.isMacOS) {
      return DynamicLibrary.open('libnpcrs.dylib');
    } else if (Platform.isWindows) {
      return DynamicLibrary.open('npcrs.dll');
    } else {
      throw UnsupportedError('Unsupported platform: ${Platform.operatingSystem}');
    }
  }

  void _bindAll() {
    freeString = _lib.lookupFunction<NpcFreeStringNative, NpcFreeStringDart>(
        'npcrs_free_string');

    teamLoad = _lib
        .lookupFunction<NpcTeamLoadNative, NpcTeamLoadDart>('npcrs_team_load');
    teamFree = _lib
        .lookupFunction<NpcTeamFreeNative, NpcTeamFreeDart>('npcrs_team_free');
    teamNpcCount = _lib.lookupFunction<NpcTeamNpcCountNative,
        NpcTeamNpcCountDart>('npcrs_team_npc_count');
    teamNpcNames = _lib.lookupFunction<NpcTeamNpcNamesNative,
        NpcTeamNpcNamesDart>('npcrs_team_npc_names');
    teamJinxNames = _lib.lookupFunction<NpcTeamJinxNamesNative,
        NpcTeamJinxNamesDart>('npcrs_team_jinx_names');
    teamContext = _lib.lookupFunction<NpcTeamContextNative, NpcTeamContextDart>(
        'npcrs_team_context');

    npcLoad = _lib
        .lookupFunction<NpcNpcLoadNative, NpcNpcLoadDart>('npcrs_npc_load');
    npcFree = _lib
        .lookupFunction<NpcNpcFreeNative, NpcNpcFreeDart>('npcrs_npc_free');
    npcName = _lib
        .lookupFunction<NpcNpcNameNative, NpcNpcNameDart>('npcrs_npc_name');
    npcSystemPrompt = _lib.lookupFunction<NpcNpcSystemPromptNative,
        NpcNpcSystemPromptDart>('npcrs_npc_system_prompt');
    npcToJson = _lib.lookupFunction<NpcNpcToJsonNative, NpcNpcToJsonDart>(
        'npcrs_npc_to_json');

    shellCreate = _lib.lookupFunction<NpcShellCreateNative, NpcShellCreateDart>(
        'npcrs_shell_create');
    shellFree = _lib.lookupFunction<NpcShellFreeNative, NpcShellFreeDart>(
        'npcrs_shell_free');
    shellProcessCommand = _lib.lookupFunction<NpcShellProcessCommandNative,
        NpcShellProcessCommandDart>('npcrs_shell_process_command');
    shellSetModel = _lib.lookupFunction<NpcShellSetModelNative,
        NpcShellSetModelDart>('npcrs_shell_set_model');
    setApiKey = _lib.lookupFunction<NpcSetApiKeyNative, NpcSetApiKeyDart>(
        'npcrs_set_api_key');

    shellProcessCommandTools = _lib.lookupFunction<
        NpcShellProcessCommandToolsNative,
        NpcShellProcessCommandToolsDart>('npcrs_shell_process_command_tools');
    shellPushToolResults = _lib.lookupFunction<NpcShellPushToolResultsNative,
        NpcShellPushToolResultsDart>('npcrs_shell_push_tool_results');
    shellClearMessages = _lib.lookupFunction<NpcShellClearMessagesNative,
        NpcShellClearMessagesDart>('npcrs_shell_clear_messages');
    cancelInference = _lib.lookupFunction<NpcCancelInferenceNative,
        NpcCancelInferenceDart>('npcrs_cancel_inference');
  }
}

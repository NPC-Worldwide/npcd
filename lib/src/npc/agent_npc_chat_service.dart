import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'jinx_executor.dart';
import 'jinx_models.dart';
import 'jinx_parser.dart';
import 'npc_service.dart';

/// Role of a message in an agent conversation.
enum AgentMessageRole { system, user, assistant }

/// A single message in an agent conversation.
class AgentMessage {
  final AgentMessageRole role;
  final String text;

  AgentMessage({required this.role, required this.text});

  Map<String, String> toJson() => {
        'role': switch (role) {
          AgentMessageRole.system => 'system',
          AgentMessageRole.user => 'user',
          AgentMessageRole.assistant => 'assistant',
        },
        'content': text,
      };
}

/// Events emitted during an agent turn.
sealed class AgentEvent {}

/// Emitted while the agent is thinking or synthesizing.
class AgentThinking extends AgentEvent {
  final String message;
  AgentThinking(this.message);
}

/// Emitted when the agent decides to call a jinx.
class AgentJinxCall extends AgentEvent {
  final String jinxName;
  final Map<String, String> params;
  AgentJinxCall(this.jinxName, this.params);
}

/// Emitted with the result of a jinx execution.
class AgentJinxResult extends AgentEvent {
  final String jinxName;
  final String result;
  AgentJinxResult(this.jinxName, this.result);
}

/// Emitted with the final text response.
class AgentResponse extends AgentEvent {
  final String text;
  AgentResponse(this.text);
}

/// Emitted when an error occurs.
class AgentError extends AgentEvent {
  final String error;
  AgentError(this.error);
}

/// Signature for a function that runs inference given a prompt.
///
/// The prompt is a single string containing the full context the host app
/// assembled. The function returns the model's raw output.
typedef AgentInference = Future<String> Function(String prompt);

/// Signature for building an app-specific system prompt.
typedef SystemPromptBuilder = Future<String> Function(
  String npcName,
  String teamContext,
  List<JinxDefinition> jinxes,
);

/// Parsed action from the LLM.
class _AgentAction {
  final String action; // "answer" or "invoke_jinx"
  final String? jinxName;
  final Map<String, String>? arguments;

  _AgentAction({required this.action, this.jinxName, this.arguments});
}

/// Generic agent chat service that orchestrates:
///   1. Loading the NPC team and jinx definitions.
///   2. Building a system prompt that exposes available jinxes.
///   3. Running inference through a host-provided callback.
///   4. Parsing jinx invocations from model output.
///   5. Executing jinxes via [JinxExecutor] and feeding results back.
///
/// Host apps provide the inference backend (local GGUF via fllama, remote API
/// via [NpcService], etc.) by supplying [inference]. They may also register
/// custom jinx handlers on [JinxExecutor.instance].
///
/// This mirrors the npcpy check_llm_command flow:
///   - First inference decides the action sequence (answer vs invoke_jinx).
///   - For invoke_jinx, the jinx is executed and its output is the step output.
///   - For answer, a second inference is run with a direct-answer prompt.
class AgentNpcChatService {
  final String npcName;
  final String appName;
  final String appDescription;
  final AgentInference inference;
  final SystemPromptBuilder? systemPromptBuilder;
  final int maxIterations;
  final int maxHistoryMessages;

  AgentNpcChatService({
    required this.npcName,
    required this.appName,
    required this.inference,
    this.appDescription = '',
    this.systemPromptBuilder,
    this.maxIterations = 5,
    this.maxHistoryMessages = 24,
  });

  final List<AgentMessage> _messages = [];
  final JinxExecutor _executor = JinxExecutor.instance;
  List<JinxDefinition> _jinxes = [];
  bool _initialized = false;
  String? _systemPrompt;

  /// Whether the service has been initialized.
  bool get isInitialized => _initialized;

  /// Initialize by loading the NPC team and jinxes.
  ///
  /// [teamDir] is the directory containing `.npc`, `.jinx`, and `.ctx` files.
  /// If omitted, `npc_team` under the app documents directory is used.
  /// [defaultTeamBuilder] creates the team when the directory is missing.
  Future<bool> initialize({
    String? teamDir,
    NpcTeamBuilder? defaultTeamBuilder,
  }) async {
    try {
      final npc = NpcService.instance;
      if (!npc.isInitialized) {
        await npc.initialize(defaultTeamBuilder: defaultTeamBuilder);
      }

      final effectiveTeamDir = teamDir ?? await _defaultTeamDir();
      _jinxes = await JinxParser.loadAllFromDirectory('$effectiveTeamDir/jinxes');

      final activeNpc = npc.currentNpc.isNotEmpty ? npc.currentNpc : npcName;
      if (systemPromptBuilder != null) {
        _systemPrompt = await systemPromptBuilder!(activeNpc, npc.teamContext, _jinxes);
      } else {
        _systemPrompt = await _defaultSystemPrompt(activeNpc, npc.teamContext);
      }

      _messages.clear();
      if (_systemPrompt != null && _systemPrompt!.isNotEmpty) {
        _messages.add(AgentMessage(role: AgentMessageRole.system, text: _systemPrompt!));
      }

      _initialized = true;
      return true;
    } catch (e) {
      debugPrint('AgentNpcChatService init error: $e');
      return false;
    }
  }

  Future<String> _defaultTeamDir() async {
    final docs = await getApplicationDocumentsDirectory();
    return '${docs.path}/npc_team';
  }

  /// Default system prompt builder.
  Future<String> _defaultSystemPrompt(String activeNpc, String teamContext) async {
    final buffer = StringBuffer();
    buffer.writeln('You are $activeNpc, the on-device assistant for $appName.');
    if (appDescription.isNotEmpty) {
      buffer.writeln(appDescription);
    }
    if (teamContext.isNotEmpty) {
      buffer.writeln(teamContext);
    }
    buffer.writeln('');
    buffer.writeln('You control this device by invoking jinxes (template-execution scripts).');
    buffer.writeln('EVERY device/app/camera/maps/settings/phone/wifi/flashlight request MUST be answered with a JSON action array.');
    buffer.writeln('General knowledge or chat questions use the answer action.');
    buffer.writeln('');
    buffer.writeln('Available jinxes:');
    for (final jinx in _jinxes) {
      buffer.writeln('- ${jinx.jinxName}: ${jinx.description}');
      if (jinx.inputs.isNotEmpty) {
        buffer.writeln('  inputs: ${jinx.inputs.join(', ')}');
      }
    }
    buffer.writeln('');
    buffer.writeln('MANDATORY FORMAT: output ONLY a JSON array. No markdown, no prose, no emoji, no explanation. Begin with [ and end with ].');
    buffer.writeln('');
    buffer.writeln('USAGE EXAMPLES — your entire response must be exactly the JSON shown after =>:');
    buffer.writeln('User: "Open the camera"              => [{"action":"invoke_jinx","jinx_name":"open_camera"}]');
    buffer.writeln('User: "Take a photo"                 => [{"action":"invoke_jinx","jinx_name":"open_camera"}]');
    buffer.writeln('User: "Open Maps"                    => [{"action":"invoke_jinx","jinx_name":"open_maps"}]');
    buffer.writeln('User: "Navigate home"                => [{"action":"invoke_jinx","jinx_name":"open_maps","arguments":{"input":"home"}}]');
    buffer.writeln('User: "Open Settings"                => [{"action":"invoke_jinx","jinx_name":"open_settings"}]');
    buffer.writeln('User: "Open Bluetooth settings"      => [{"action":"invoke_jinx","jinx_name":"open_settings","arguments":{"input":"bluetooth"}}]');
    buffer.writeln('User: "Turn on Wi-Fi"                => [{"action":"invoke_jinx","jinx_name":"toggle_wifi","arguments":{"input":"on"}}]');
    buffer.writeln('User: "Turn off flashlight"          => [{"action":"invoke_jinx","jinx_name":"toggle_flashlight","arguments":{"input":"off"}}]');
    buffer.writeln('User: "Open Calculator"              => [{"action":"invoke_jinx","jinx_name":"open_app","arguments":{"input":"calculator"}}]');
    buffer.writeln('User: "Call Mom"                     => [{"action":"invoke_jinx","jinx_name":"call_contact","arguments":{"input":"Mom"}}]');
    buffer.writeln('User: "What is 2+2?"                 => [{"action":"answer"}]');
    buffer.writeln('User: "Tell me a joke"               => [{"action":"answer"}]');
    buffer.writeln('');
    buffer.writeln('RULES:');
    buffer.writeln('1. Device/app/camera/maps/settings/phone requests MUST use invoke_jinx.');
    buffer.writeln('2. If no jinx matches exactly, still try the closest jinx instead of answering directly.');
    buffer.writeln('3. Output ONLY the JSON array. Nothing else.');
    return buffer.toString();
  }

  /// Build the full prompt string from the current message history.
  String _buildPrompt({bool appendJsonInstruction = false}) {
    final buffer = StringBuffer();
    final userIdx = _messages.lastIndexWhere((m) => m.role == AgentMessageRole.user);
    for (int i = 0; i < _messages.length; i++) {
      final message = _messages[i];
      final roleLabel = switch (message.role) {
        AgentMessageRole.system => 'System',
        AgentMessageRole.user => 'User',
        AgentMessageRole.assistant => 'Assistant',
      };
      var text = message.text;
      if (appendJsonInstruction && i == userIdx) {
        text = '$text\n\nMANDATORY: respond with ONLY a JSON array of actions, starting with [ and ending with ]. '
            'Example: [{"action":"invoke_jinx","jinx_name":"open_camera"}] or [{"action":"answer"}]. '
            'No markdown, no prose, no emoji, no explanation.';
      }
      buffer.writeln('$roleLabel: $text');
    }
    buffer.writeln('Assistant:');
    return buffer.toString().trim();
  }

  /// Trim message history to prevent context overflow.
  void _trimMessages() {
    if (_messages.length <= maxHistoryMessages) return;
    final systemIdx = _messages.indexWhere((m) => m.role == AgentMessageRole.system);
    final system = systemIdx >= 0 ? _messages[systemIdx] : null;
    final recent = _messages.sublist(
      _messages.length - maxHistoryMessages + (system != null ? 1 : 0),
    );
    _messages.clear();
    if (system != null) _messages.add(system);
    _messages.addAll(recent);
  }

  /// Send a message in agent mode and emit events.
  ///
  /// The host-provided [inference] callback receives the assembled prompt
  /// and returns the model's raw output.
  Stream<AgentEvent> sendMessage(String userInput) async* {
    if (!_initialized) {
      final ok = await initialize();
      if (!ok) {
        yield AgentError('Failed to initialize agent. Check NPC team setup.');
        return;
      }
    }

    _messages.add(AgentMessage(role: AgentMessageRole.user, text: userInput));
    _trimMessages();

    if (_jinxes.isEmpty) {
      yield AgentThinking('Thinking...');
      final output = await inference(_buildPrompt());
      final response = output.trim().isEmpty
          ? 'I don\'t have any tools available right now, but I can still chat.'
          : output.trim();
      _messages.add(AgentMessage(role: AgentMessageRole.assistant, text: response));
      yield AgentResponse(response);
      return;
    }

    // Turn 1: ask the model to choose actions.
    yield AgentThinking('Thinking...');
    final actionOutput = await inference(_buildPrompt(appendJsonInstruction: true));
    if (actionOutput.isEmpty) {
      _messages.add(AgentMessage(role: AgentMessageRole.assistant, text: 'The model returned an empty response.'));
      yield AgentResponse('The model returned an empty response.');
      return;
    }

    final actions = _extractActions(actionOutput) ?? [];
    if (actions.isEmpty) {
      final response = actionOutput.trim();
      _messages.add(AgentMessage(role: AgentMessageRole.assistant, text: response));
      yield AgentResponse(response);
      return;
    }

    final stepOutputs = <String>[];

    for (final action in actions) {
      if (action.action == 'invoke_jinx' && action.jinxName != null) {
        yield AgentJinxCall(action.jinxName!, action.arguments ?? {});

        final jinx = _jinxes.firstWhere(
          (j) => j.jinxName == action.jinxName,
          orElse: () => JinxDefinition(
            jinxName: '',
            description: '',
            inputs: [],
            steps: [],
          ),
        );

        String result;
        if (jinx.jinxName.isEmpty) {
          result = 'Error: jinx "${action.jinxName}" not found.';
        } else {
          result = await _executor.execute(jinx, action.arguments ?? {});
        }

        yield AgentJinxResult(action.jinxName!, result);
        stepOutputs.add(result);

        _messages.add(AgentMessage(
          role: AgentMessageRole.assistant,
          text: '[Tool Call: ${action.jinxName}(${jsonEncode(action.arguments)})]',
        ));
        _messages.add(AgentMessage(
          role: AgentMessageRole.user,
          text: '[Tool Result]:\n$result',
        ));
        _trimMessages();
      } else {
        // action == "answer"
        yield AgentThinking('Answering...');
        final answerPrompt = _directAnswerPrompt(userInput);
        final answer = await inference(answerPrompt);
        final response = answer.trim().isEmpty ? actionOutput.trim() : answer.trim();
        stepOutputs.add(response);
        _messages.add(AgentMessage(role: AgentMessageRole.assistant, text: response));
        _trimMessages();
      }
    }

    final finalResponse = stepOutputs.isEmpty
        ? 'No response was produced.'
        : (stepOutputs.length == 1 ? stepOutputs.first : stepOutputs.join('\n'));

    yield AgentResponse(finalResponse);
  }

  String _directAnswerPrompt(String command) {
    return 'The user asked: $command\n\nProvide a direct answer. Do not reference tools or jinxes.';
  }

  /// Clear conversation history but keep the system prompt.
  void clearHistory() {
    if (_systemPrompt != null && _systemPrompt!.isNotEmpty) {
      _messages.clear();
      _messages.add(AgentMessage(role: AgentMessageRole.system, text: _systemPrompt!));
    } else {
      _messages.clear();
    }
  }

  /// Get the conversation history as role/content maps.
  List<Map<String, String>> get history {
    return _messages
        .where((m) => m.role != AgentMessageRole.system)
        .map((m) => m.toJson())
        .toList();
  }

  // ─── Action extraction ───

  /// Extract JSON actions from model output.
  /// Tries JSON array/object first, falls back to XML jinx_call.
  List<_AgentAction>? _extractActions(String text) {
    final jsonBlock = _extractJsonBlock(text);
    if (jsonBlock != null) {
      final parsed = _parseJsonActions(jsonBlock);
      if (parsed != null && parsed.isNotEmpty) return parsed;
    }

    final xmlAction = _tryExtractXmlJinxCall(text);
    if (xmlAction != null) return [xmlAction];

    return null;
  }

  /// Extract the outermost JSON object or array by counting braces/brackets.
  String? _extractJsonBlock(String text) {
    int? start;
    String? closer;
    for (int i = 0; i < text.length; i++) {
      final ch = text[i];
      if (ch == '{' || ch == '[') {
        start = i;
        closer = ch == '{' ? '}' : ']';
        break;
      }
    }
    if (start == null || closer == null) return null;

    int depth = 1;
    for (int i = start + 1; i < text.length; i++) {
      if (text[i] == text[start]) depth++;
      if (text[i] == closer) depth--;
      if (depth == 0) {
        return text.substring(start, i + 1);
      }
    }
    return null;
  }

  List<_AgentAction>? _parseJsonActions(String jsonStr) {
    try {
      final decoded = jsonDecode(jsonStr);
      final actions = <_AgentAction>[];

      final items = decoded is List ? decoded : [decoded];
      for (final item in items) {
        if (item is! Map) continue;
        final action = item['action']?.toString();
        if (action == null || action.isEmpty) continue;

        final jinxName = item['jinx_name']?.toString() ?? item['jinxName']?.toString();
        final arguments = <String, String>{};
        final argsMap = item['arguments'] as Map? ??
            item['params'] as Map? ??
            item['parameters'] as Map?;
        if (argsMap != null) {
          argsMap.forEach((k, v) {
            arguments[k.toString()] = v.toString();
          });
        }

        actions.add(_AgentAction(
          action: action,
          jinxName: jinxName,
          arguments: arguments.isNotEmpty ? arguments : null,
        ));
      }

      return actions.isNotEmpty ? actions : null;
    } catch (e) {
      return null;
    }
  }

  _AgentAction? _tryExtractXmlJinxCall(String text) {
    final regex = RegExp(
      r'<jinx_call>\s*(\{.*?\})\s*</jinx_call>',
      dotAll: true,
    );
    final match = regex.firstMatch(text);
    if (match != null) {
      try {
        final jsonStr = match.group(1)!;
        final parsed = jsonDecode(jsonStr) as Map<String, dynamic>;
        final jinxName = parsed['jinx']?.toString() ?? parsed['jinx_name']?.toString();
        final paramsMap = (parsed['params'] as Map<String, dynamic>? ??
                parsed['arguments'] as Map<String, dynamic>? ??
                {})
            .map((k, v) => MapEntry(k, v.toString()));
        if (jinxName != null && jinxName.isNotEmpty) {
          return _AgentAction(
            action: 'invoke_jinx',
            jinxName: jinxName,
            arguments: paramsMap,
          );
        }
      } catch (e) {
        // malformed
      }
    }
    return null;
  }
}

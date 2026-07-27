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
  ///
  /// Instructs the model to decide between direct answers and jinx invocations,
  /// and lists every available jinx with its schema.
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
    buffer.writeln('Determine the nature of the user\'s request:');
    buffer.writeln('1. Should a jinx be invoked? A jinx is a template-execution script that controls the device or app.');
    buffer.writeln('2. Is it a general knowledge question?');
    buffer.writeln('');
    buffer.writeln('Use jinxes ONLY for device/app actions listed below.');
    buffer.writeln('For general questions, answer directly without a jinx.');
    buffer.writeln('');
    buffer.writeln('Available jinxes:');
    for (final jinx in _jinxes) {
      buffer.writeln('- ${jinx.jinxName}: ${jinx.description}');
      if (jinx.inputs.isNotEmpty) {
        buffer.writeln('  inputs: ${jinx.inputs.join(', ')}');
      }
    }
    buffer.writeln('');
    buffer.writeln('To use a jinx, return ONLY a JSON array like:');
    buffer.writeln('[{"action": "invoke_jinx", "jinx_name": "open_app", "arguments": {"app_name": "Maps"}}]');
    buffer.writeln('');
    buffer.writeln('For direct answers, return:');
    buffer.writeln('[{"action": "answer"}]');
    buffer.writeln('');
    buffer.writeln('Return only the JSON. No markdown, no explanation outside the JSON.');
    buffer.writeln('Keep responses concise and helpful for mobile.');
    return buffer.toString();
  }

  /// Build the full prompt string from the current message history.
  String _buildPrompt() {
    final buffer = StringBuffer();
    for (final message in _messages) {
      final roleLabel = switch (message.role) {
        AgentMessageRole.system => 'System',
        AgentMessageRole.user => 'User',
        AgentMessageRole.assistant => 'Assistant',
      };
      buffer.writeln('$roleLabel: ${message.text}');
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

    String? finalResponse;
    for (int i = 0; i < maxIterations; i++) {
      yield AgentThinking(i == 0 ? 'Thinking...' : 'Synthesizing...');

      final output = await inference(_buildPrompt());
      if (output.isEmpty) {
        finalResponse = 'The model returned an empty response.';
        break;
      }

      final actions = _extractActions(output);
      if (actions != null && actions.isNotEmpty) {
        bool hadJinx = false;

        for (final action in actions) {
          if (action.action == 'invoke_jinx' && action.jinxName != null) {
            hadJinx = true;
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

            _messages.add(AgentMessage(
              role: AgentMessageRole.assistant,
              text: '[Tool Call: ${action.jinxName}(${jsonEncode(action.arguments)})]',
            ));
            _messages.add(AgentMessage(
              role: AgentMessageRole.user,
              text: '[Tool Result]:\n$result',
            ));
            _trimMessages();
          }
        }

        if (hadJinx) continue;

        finalResponse = output.trim();
        _messages.add(AgentMessage(role: AgentMessageRole.assistant, text: finalResponse));
        break;
      }

      finalResponse = output.trim();
      _messages.add(AgentMessage(role: AgentMessageRole.assistant, text: finalResponse));
      break;
    }

    finalResponse ??= 'Agent reached the maximum number of iterations without a final answer.';

    yield AgentResponse(finalResponse);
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

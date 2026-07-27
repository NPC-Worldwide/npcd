/// Data models for NPC jinxes (tools), aligned with the npcrs .jinx format.
///
/// A jinx file looks like:
///   #!/usr/bin/env npc
///   jinx_name: open_app
///   description: Open an installed app
///   inputs:
///     - app_name
///   steps:
///     - name: launch
///       engine: dart
///       code: "openApp({{ app_name }})"
library;

/// A single step inside a jinx definition.
class JinxStep {
  final String name;
  final String engine;
  final String code;

  JinxStep({required this.name, required this.engine, required this.code});
}

/// A parsed jinx definition.
class JinxDefinition {
  final String jinxName;
  final String description;
  final List<String> inputs;
  final List<JinxStep> steps;

  JinxDefinition({
    required this.jinxName,
    required this.description,
    required this.inputs,
    required this.steps,
  });

  /// Build a tool schema for LLM prompting.
  Map<String, dynamic> toSchema() {
    final props = <String, dynamic>{};
    for (final input in inputs) {
      props[input] = {'type': 'string', 'description': input};
    }
    return {
      'name': jinxName,
      'description': description,
      'parameters': {
        'type': 'object',
        'properties': props,
        'required': inputs,
      },
    };
  }
}

/// Parsed invocation of a jinx from model output.
class JinxInvocation {
  final String jinxName;
  final Map<String, String> params;

  JinxInvocation({required this.jinxName, required this.params});
}

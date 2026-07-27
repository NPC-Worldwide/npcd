import 'dart:io';

import 'jinx_models.dart';

/// Parses `.jinx` files into [JinxDefinition] objects.
///
/// Supports the npcrs YAML subset used for jinxes:
///   jinx_name: open_app
///   description: Open an installed app
///   inputs:
///     - app_name
///   steps:
///     - name: launch
///       engine: dart
///       code: "openApp({{ app_name }})"
class JinxParser {
  /// Parse a single jinx definition from YAML-like text.
  static JinxDefinition? parse(String content) {
    final lines = content.split('\n');
    String? jinxName;
    String? description;
    final inputs = <String>[];
    final steps = <JinxStep>[];

    String? currentKey;
    final listBuffer = <String>[];
    String? stepName;
    String? stepEngine;
    String? stepCode;

    void flushStep() {
      if (stepName != null && stepEngine != null && stepCode != null) {
        steps.add(JinxStep(name: stepName!, engine: stepEngine!, code: stepCode!));
      }
      stepName = null;
      stepEngine = null;
      stepCode = null;
    }

    for (final raw in lines) {
      final line = raw.trimRight();
      if (line.startsWith('#!')) continue; // shebang
      if (line.trim().isEmpty || line.trim().startsWith('#')) {
        if (currentKey == 'steps') flushStep();
        continue;
      }

      // Top-level key: value
      final topMatch = RegExp(r'^(\w+):\s*(.*)\$').firstMatch(line);
      if (topMatch != null && !line.startsWith('  ') && !line.startsWith('-')) {
        final key = topMatch.group(1)!;
        final value = topMatch.group(2)!.trim();

        if (currentKey == 'inputs' && listBuffer.isNotEmpty) {
          inputs.addAll(listBuffer);
          listBuffer.clear();
        }
        if (currentKey == 'steps') flushStep();

        currentKey = key;
        if (key == 'jinx_name') jinxName = value;
        if (key == 'description') description = value;
        if (key == 'inputs') {
          // value might be inline list like [foo, bar]
          if (value.isNotEmpty) {
            final inline = value
                .replaceAll('[', '')
                .replaceAll(']', '')
                .split(',')
                .map((s) => s.trim())
                .where((s) => s.isNotEmpty)
                .toList();
            inputs.addAll(inline);
          }
        }
        continue;
      }

      // List item under current key
      final listMatch = RegExp(r'^-\s*(.*)\$').firstMatch(line);
      if (listMatch != null) {
        final value = listMatch.group(1)!.trim();
        if (currentKey == 'inputs') {
          inputs.add(value);
        } else if (currentKey == 'steps') {
          // New step
          flushStep();
          // "name: execute" list item
          final nameMatch = RegExp(r'name:\s*(\S+)').firstMatch(value);
          if (nameMatch != null) stepName = nameMatch.group(1);
        }
        continue;
      }

      // Nested key under step
      final nestedMatch = RegExp(r'^\s+(\w+):\s*(.*)\$').firstMatch(line);
      if (nestedMatch != null) {
        final nKey = nestedMatch.group(1)!;
        final nVal = nestedMatch.group(2)!.trim();
        if (currentKey == 'steps' || stepName != null) {
          if (nKey == 'name') stepName = _stripQuotes(nVal);
          if (nKey == 'engine') stepEngine = _stripQuotes(nVal);
          if (nKey == 'code') stepCode = _stripQuotes(nVal);
        }
      }
    }

    if (currentKey == 'inputs' && listBuffer.isNotEmpty) {
      inputs.addAll(listBuffer);
    }
    if (currentKey == 'steps') flushStep();

    if (jinxName == null || description == null) return null;
    return JinxDefinition(
      jinxName: jinxName,
      description: description,
      inputs: inputs,
      steps: steps,
    );
  }

  static String _stripQuotes(String s) {
    if (s.length >= 2) {
      if ((s.startsWith('"') && s.endsWith('"')) ||
          (s.startsWith("'") && s.endsWith("'"))) {
        return s.substring(1, s.length - 1);
      }
    }
    return s;
  }

  /// Load every `.jinx` file in [dirPath] into a list of definitions.
  static Future<List<JinxDefinition>> loadAllFromDirectory(String dirPath) async {
    final dir = Directory(dirPath);
    if (!await dir.exists()) return [];
    final definitions = <JinxDefinition>[];
    await for (final entity in dir.list()) {
      if (entity is File && entity.path.endsWith('.jinx')) {
        try {
          final content = await entity.readAsString();
          final parsed = parse(content);
          if (parsed != null) definitions.add(parsed);
        } catch (e) {
          // Skip malformed jinx files
        }
      }
    }
    return definitions;
  }
}

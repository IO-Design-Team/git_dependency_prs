import 'dart:io';

import 'package:git_dependency_prs/git_dependency_reference.dart';
import 'package:git_dependency_prs/lint.dart';
import 'package:yaml/yaml.dart';

final _prCommentRegex = RegExp(r'^#\s*pr:\s*(\S+)', caseSensitive: false);
final _ignoreCommentRegex = RegExp(r'^#\s*ignore:\s*(.+)$');

/// Get all git dependencies from the local pubspec.yaml
Iterable<GitDependencyReference> loadGitDependencies([
  String location = 'pubspec.yaml',
]) {
  final rawPubspec = File(location).readAsStringSync();
  final lines = rawPubspec.split('\n');
  final pubspec = loadYamlNode(rawPubspec);
  if (pubspec is! YamlMap) return const [];

  final gitDependencies = {
    ..._filterGitDependencies(
      'dependencies',
      pubspec.nodes['dependencies'],
      lines,
    ),
    ..._filterGitDependencies(
      'dev_dependencies',
      pubspec.nodes['dev_dependencies'],
      lines,
    ),
    ..._filterGitDependencies(
      'dependency_overrides',
      pubspec.nodes['dependency_overrides'],
      lines,
    ),
  }.values;

  return gitDependencies;
}

Map<String, GitDependencyReference> _filterGitDependencies(
  String location,
  YamlNode? dependencies,
  List<String> lines,
) {
  if (dependencies is! YamlMap) {
    return {};
  }

  final gitDependencies = <String, GitDependencyReference>{};
  for (final entry in dependencies.nodes.entries) {
    final keyNode = entry.key as YamlNode;
    final key = keyNode.value;
    final valueNode = entry.value;
    if (key is! String || valueNode is! YamlMap) continue;
    final git = valueNode['git'];
    if (git == null) continue;

    final ref = git is Map ? git['ref'] as String? : null;
    final comments = _extractComments(keyNode, lines);

    final prs = <String>[];
    final ignore = <GdpLint>[];
    for (final comment in comments) {
      final prMatch = _prCommentRegex.firstMatch(comment);
      if (prMatch != null) {
        prs.add(prMatch.group(1)!);
        continue;
      }

      final ignoreMatch = _ignoreCommentRegex.firstMatch(comment);
      if (ignoreMatch != null) {
        ignore.addAll(
          ignoreMatch
              .group(1)!
              .split(',')
              .map((e) => e.trim())
              .map(GdpLint.fromCode)
              .whereType<GdpLint>(),
        );
      }
    }

    gitDependencies[key] = GitDependencyReference(
      location: location,
      name: key,
      prs: prs,
      ref: ref,
      ignore: ignore,
    );
  }

  return gitDependencies;
}

List<String> _extractComments(YamlNode keyNode, List<String> lines) {
  final keyLine = keyNode.span.start.line;
  final keyIndent = keyNode.span.start.column;

  final leading = <String>[];
  for (var i = keyLine - 1; i >= 0; i--) {
    final line = lines[i];
    final trimmed = line.trim();
    if (trimmed.isEmpty || !trimmed.startsWith('#')) break;
    final indent = line.length - line.trimLeft().length;
    if (indent != keyIndent) break;
    leading.add(trimmed);
  }

  final body = <String>[];
  for (var i = keyLine + 1; i < lines.length; i++) {
    final line = lines[i];
    final trimmed = line.trim();
    if (trimmed.isEmpty) continue;
    final indent = line.length - line.trimLeft().length;
    if (indent <= keyIndent) break;
    if (trimmed.startsWith('#')) {
      body.add(trimmed);
    }
  }

  return [...leading.reversed, ...body];
}

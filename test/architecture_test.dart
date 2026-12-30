import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 架构守卫：用静态规则锁住分层方向，防止后续改动重新引入反向依赖。
void main() {
  // 必须用绝对路径：相对路径形如 lib/domain/...，
  // 匹配不上下面 '/lib/domain/' 等判定串，守卫会全部空转恒绿。
  final lib = Directory('lib').absolute;
  final files = lib
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList();

  // Windows 上 File.path 用反斜杠，直接 contains('/lib/domain/')
  // 会全部匹配不上、守卫空转恒绿；所有路径判定先统一成正斜杠。
  String norm(String path) => path.replaceAll('\\', '/');
  bool inLayer(File f, String layer) => norm(f.path).contains('/lib/$layer/');
  final importRe = RegExp(
    r'''^\s*(?:import|export)\s+['"]([^'"]+)['"]''',
    multiLine: true,
  );

  List<String> importsOf(File file) {
    return importRe
        .allMatches(file.readAsStringSync())
        .map((m) => m.group(1)!)
        .toList();
  }

  String resolvedPath(File file, String uri) {
    if (uri.startsWith('package:gdbtu_kebiao/')) {
      return norm(
          '${Directory.current.path}/lib/${uri.substring('package:gdbtu_kebiao/'.length)}');
    }
    if (uri.startsWith('package:') || uri.startsWith('dart:')) return uri;
    return norm(file.uri.resolve(uri).toFilePath());
  }

  test('守卫本身不空转：各层都扫到了文件', () {
    // 路径判定一旦失效（如 Windows 反斜杠），下面各层会扫到 0 个文件
    // 并恒绿；先锁住每层非空，判定坏了这里先红。
    for (final layer in ['domain', 'application', 'ui', 'core']) {
      expect(files.where((f) => inLayer(f, layer)), isNotEmpty,
          reason: '$layer 层扫到 0 个文件，分层守卫已空转');
    }
  });

  test('domain 层不依赖 Flutter、UI、具体服务或基础设施', () {
    final violations = <String>[];
    for (final f in files.where((f) => inLayer(f, 'domain'))) {
      for (final raw in importsOf(f)) {
        if (raw.startsWith('package:flutter/')) {
          violations.add('${f.path} -> $raw');
          continue;
        }
        final p = resolvedPath(f, raw);
        if (p.contains('/lib/ui/') ||
            p.contains('/lib/services/') ||
            p.contains('/lib/infrastructure/') ||
            p.contains('/lib/application/')) {
          violations.add('${f.path} -> $raw');
        }
      }
    }
    expect(violations, isEmpty,
        reason: 'domain 只能依赖 core/models/domain：\n${violations.join('\n')}');
  });

  test('application 层只依赖 contracts/domain/models，不依赖 UI 或具体实现', () {
    final violations = <String>[];
    for (final f in files.where((f) => inLayer(f, 'application'))) {
      // AppScope 是 InheritedWidget 挂载点，天然需要 widgets，明确豁免。
      if (norm(f.path).endsWith('/lib/application/app_scope.dart')) {
        continue;
      }
      for (final raw in importsOf(f)) {
        if (raw.startsWith('package:flutter/material.dart') ||
            raw.startsWith('package:flutter/widgets.dart') ||
            raw.startsWith('package:flutter/cupertino.dart')) {
          violations.add('${f.path} -> $raw');
          continue;
        }
        final p = resolvedPath(f, raw);
        if (p.contains('/lib/ui/') ||
            p.contains('/lib/services/') ||
            p.contains('/lib/infrastructure/')) {
          violations.add('${f.path} -> $raw');
        }
      }
    }
    expect(violations, isEmpty,
        reason: 'application 层越界引用：\n${violations.join('\n')}');
  });

  test('UI 层不直接依赖 services、infrastructure 或 app.dart 组合根', () {
    final violations = <String>[];
    for (final f in files.where((f) => inLayer(f, 'ui'))) {
      for (final raw in importsOf(f)) {
        final p = resolvedPath(f, raw);
        if (p.contains('/lib/services/') ||
            p.contains('/lib/infrastructure/') ||
            p.endsWith('/lib/app.dart')) {
          violations.add('${f.path} -> $raw');
        }
      }
    }
    expect(violations, isEmpty, reason: 'UI 层越界引用：\n${violations.join('\n')}');
  });

  test('core 层保持纯净（无 Flutter、UI、服务、基础设施、应用或领域依赖）', () {
    final violations = <String>[];
    for (final f in files.where((f) => inLayer(f, 'core'))) {
      for (final raw in importsOf(f)) {
        if (raw.startsWith('package:flutter/')) {
          violations.add('${f.path} -> $raw');
          continue;
        }
        final p = resolvedPath(f, raw);
        if (p.contains('/lib/ui/') ||
            p.contains('/lib/services/') ||
            p.contains('/lib/infrastructure/') ||
            p.contains('/lib/application/') ||
            p.contains('/lib/domain/')) {
          violations.add('${f.path} -> $raw');
        }
      }
    }
    expect(violations, isEmpty,
        reason: 'core 层越界引用：\n${violations.join('\n')}');
  });

  test('只有组合根 app.dart 与 infrastructure 内部可以引用 infrastructure', () {
    final violations = <String>[];
    for (final f in files) {
      final normalized = norm(f.path);
      // services/ 是旧 import 兼容转发层，允许其 export infrastructure 实现。
      if (normalized.contains('/lib/infrastructure/') ||
          normalized.contains('/lib/services/') ||
          normalized.endsWith('/lib/app.dart')) {
        continue;
      }
      for (final raw in importsOf(f)) {
        final p = resolvedPath(f, raw);
        if (p.contains('/lib/infrastructure/')) {
          violations.add('${f.path} -> $raw');
        }
      }
    }
    expect(violations, isEmpty,
        reason: '仅 app.dart 可装配 infrastructure：\n${violations.join('\n')}');
  });

  test('ui 中不再保留重复的 SyncPayload 定义', () {
    for (final f in files.where((f) => inLayer(f, 'ui'))) {
      final content = f.readAsStringSync();
      expect(
        RegExp(r'\bclass\s+SyncPayload\b').hasMatch(content),
        isFalse,
        reason: '${f.path} 仍定义了 SyncPayload，应使用 lib/models/sync_payload.dart',
      );
    }
  });
}

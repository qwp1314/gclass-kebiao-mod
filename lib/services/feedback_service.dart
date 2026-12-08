import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'native_bridge.dart';

class FeedbackSubmitResult {
  final bool ok;
  final String message;
  final String? id;

  const FeedbackSubmitResult({
    required this.ok,
    required this.message,
    this.id,
  });
}

class MyFeedbackRecord {
  final String id;
  final String category;
  final String message;
  final String createdAt;
  final String? reply;
  final String? repliedAt;
  final String? seenReplyAt;

  const MyFeedbackRecord({
    required this.id,
    required this.category,
    required this.message,
    required this.createdAt,
    this.reply,
    this.repliedAt,
    this.seenReplyAt,
  });

  bool get hasReply => reply != null && reply!.trim().isNotEmpty;

  bool get hasUnreadReply {
    if (!hasReply) return false;
    final currentStamp =
        (repliedAt != null && repliedAt!.isNotEmpty) ? repliedAt! : reply!;
    return seenReplyAt != currentStamp;
  }

  MyFeedbackRecord copyWith({
    String? reply,
    String? repliedAt,
    String? seenReplyAt,
    bool clearReply = false,
  }) {
    return MyFeedbackRecord(
      id: id,
      category: category,
      message: message,
      createdAt: createdAt,
      reply: clearReply ? null : (reply ?? this.reply),
      repliedAt: clearReply ? null : (repliedAt ?? this.repliedAt),
      seenReplyAt: clearReply ? null : (seenReplyAt ?? this.seenReplyAt),
    );
  }

  factory MyFeedbackRecord.fromJson(Map<String, dynamic> json) {
    return MyFeedbackRecord(
      id: json['id'] as String? ?? '',
      category: json['category'] as String? ?? '反馈',
      message: json['message'] as String? ?? '',
      createdAt: json['createdAt'] as String? ?? '',
      reply: json['reply'] as String?,
      repliedAt: json['repliedAt'] as String?,
      seenReplyAt: json['seenReplyAt'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'category': category,
        'message': message,
        'createdAt': createdAt,
        if (reply != null) 'reply': reply,
        if (repliedAt != null) 'repliedAt': repliedAt,
        if (seenReplyAt != null) 'seenReplyAt': seenReplyAt,
      };
}

/// 反馈由 App 直接提交到项目仓库的 GitHub Issues（不跳浏览器）。
/// 令牌构建时通过 --dart-define=GH_ISSUES_TOKEN=... 注入，仓库里不留明文。
class FeedbackService {
  static const String repoOwner = 'qwp1314';
  static const String repoName = 'gclass-kebiao-mod';
  static const String _issuesUrl =
      'https://api.github.com/repos/$repoOwner/$repoName/issues';
  static const String _token = String.fromEnvironment('GH_ISSUES_TOKEN');
  static const String _storageKey = 'gclass_my_feedback_v1';
  static const int _maxLocalRecords = 20;

  static Future<List<MyFeedbackRecord>> loadHistory() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null || raw.isEmpty) return const [];
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(MyFeedbackRecord.fromJson)
          .where((r) => r.id.isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static Future<void> _saveHistory(List<MyFeedbackRecord> list) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final trimmed = list.take(_maxLocalRecords).toList();
      await prefs.setString(
        _storageKey,
        jsonEncode(trimmed.map((e) => e.toJson()).toList()),
      );
    } catch (_) {}
  }

  static int countUnreadReplies(List<MyFeedbackRecord> list) {
    return list.where((r) => r.hasUnreadReply).length;
  }

  /// 兼容旧入口：本地已无远端回复可拉，直接返回当前记录
  static Future<List<MyFeedbackRecord>> refreshReplies() => loadHistory();

  static Future<List<MyFeedbackRecord>> markAllRepliesSeen() => loadHistory();

  /// 直接在你的仓库建一条 Issue
  static Future<FeedbackSubmitResult> submit({
    required String category,
    required String message,
    required String contact,
    required String configVersion,
  }) async {
    final trimmed = message.trim();
    if (trimmed.length < 3) {
      return const FeedbackSubmitResult(
        ok: false,
        message: '请至少输入 3 个字的反馈内容',
      );
    }
    if (_token.isEmpty) {
      // 包里没内置令牌时退化为只存本机，不影响使用
      final local = await _saveLocal(
        category: category,
        message: message,
        contact: contact,
      );
      return local;
    }

    final info = await NativeBridge.getAppInfo();
    final title = '[$category] ${_headline(trimmed)}';
    final body = [
      '### $category',
      '',
      trimmed,
      '',
      '---',
      if (contact.trim().isNotEmpty) '联系方式：${contact.trim()}',
      '版本：${info.versionName} (${info.versionCode})',
      if (info.deviceModel.isNotEmpty) '机型：${info.deviceModel}',
      if (info.sdkInt > 0) 'Android SDK：${info.sdkInt}',
      '配置版本：$configVersion',
      '提交时间：${DateTime.now().toLocal()}',
    ].join('\n');

    try {
      final resp = await http
          .post(
            Uri.parse(_issuesUrl),
            headers: {
              'Authorization': 'Bearer $_token',
              'Accept': 'application/vnd.github+json',
              'X-GitHub-Api-Version': '2022-11-28',
              'Content-Type': 'application/json; charset=utf-8',
            },
            body: jsonEncode({'title': title, 'body': body}),
          )
          .timeout(const Duration(seconds: 20));

      if (resp.statusCode == 201 || resp.statusCode == 200) {
        final map = jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
        final number = (map['number'] as num?)?.toInt() ?? 0;
        final id = number > 0 ? '#$number' : 'issue';
        await _saveLocal(
          id: id,
          category: category,
          message: message,
          contact: contact,
        );
        return FeedbackSubmitResult(
          ok: true,
          message: number > 0
              ? '已提交到你仓库的 Issues #$number'
              : '已提交到你仓库的 Issues',
          id: id,
        );
      }
      if (resp.statusCode == 401 || resp.statusCode == 403) {
        return const FeedbackSubmitResult(
          ok: false,
          message: '提交令牌失效或权限不足（需 Issues 读写权限）',
        );
      }
      return FeedbackSubmitResult(
        ok: false,
        message: '提交失败（HTTP ${resp.statusCode}）',
      );
    } catch (e) {
      final msg = e.toString();
      if (msg.contains('TimeoutException')) {
        return const FeedbackSubmitResult(
          ok: false,
          message: '网络超时，请检查网络后重试',
        );
      }
      return FeedbackSubmitResult(
        ok: false,
        message: '提交失败：${msg.replaceFirst('Exception: ', '')}',
      );
    }
  }

  /// 只存本机（无令牌或离线时）
  static Future<FeedbackSubmitResult> _saveLocal({
    String? id,
    required String category,
    required String message,
    required String contact,
  }) async {
    final trimmed = message.trim();
    final recordId = id ?? 'local-${DateTime.now().millisecondsSinceEpoch}';
    final existing = await loadHistory();
    final next = [
      MyFeedbackRecord(
        id: recordId,
        category: category,
        message: contact.trim().isEmpty
            ? trimmed
            : '$trimmed\n联系方式：${contact.trim()}',
        createdAt: DateTime.now().toIso8601String(),
      ),
      ...existing.where((r) => r.id != recordId),
    ];
    await _saveHistory(next);
    return FeedbackSubmitResult(
      ok: true,
      message: '已保存在本机（共 ${next.length} 条）',
      id: recordId,
    );
  }

  /// Issue 标题只取反馈首行，避免过长
  static String _headline(String text) {
    final firstLine = text.split('\n').first.trim();
    final limit = firstLine.length > 40 ? 40 : firstLine.length;
    final cut = firstLine.substring(0, limit);
    return firstLine.length > limit ? '$cut…' : cut;
  }
}

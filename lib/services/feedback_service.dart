import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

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

/// 反馈只存在本机，不联网、不跳浏览器。
/// 需要汇总时，在「我的记录」里点复制，把文字贴到任意地方即可。
class FeedbackService {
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

  /// 保存一条本机反馈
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

    final id = 'local-${DateTime.now().millisecondsSinceEpoch}';
    final existing = await loadHistory();
    final next = [
      MyFeedbackRecord(
        id: id,
        category: category,
        message: contact.trim().isEmpty
            ? trimmed
            : '$trimmed\n联系方式：${contact.trim()}',
        createdAt: DateTime.now().toIso8601String(),
      ),
      ...existing.where((r) => r.id != id),
    ];
    await _saveHistory(next);

    return FeedbackSubmitResult(
      ok: true,
      message: '已保存在本机（共 ${next.length} 条），可点记录右侧的复制按钮取走文字',
      id: id,
    );
  }
}

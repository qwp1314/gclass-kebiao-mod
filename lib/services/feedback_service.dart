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

class FeedbackService {
  static const String _endpoint = 'https://arousx.fun/kebiao/api/feedback';
  static const String _repliesEndpoint =
      'https://arousx.fun/kebiao/api/feedback/replies';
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

  static Future<List<MyFeedbackRecord>> refreshReplies() async {
    final local = await loadHistory();
    if (local.isEmpty) return local;

    final ids = local.map((e) => e.id).take(_maxLocalRecords).join(',');
    try {
      final uri = Uri.parse(_repliesEndpoint).replace(
        queryParameters: {'ids': ids},
      );
      final resp = await http.get(uri).timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return local;

      final body =
          jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      if (body['ok'] != true) return local;
      final repliesMap =
          (body['replies'] as Map<String, dynamic>?) ?? const {};

      var changed = false;
      final merged = local.map((rec) {
        final rawEntry = repliesMap[rec.id];
        if (rawEntry is Map<String, dynamic>) {
          final replyText = (rawEntry['reply'] as String?)?.trim() ?? '';
          final repliedAt = (rawEntry['repliedAt'] as String?)?.trim() ?? '';
          if (replyText.isNotEmpty &&
              (rec.reply != replyText || rec.repliedAt != repliedAt)) {
            changed = true;
            return rec.copyWith(reply: replyText, repliedAt: repliedAt);
          }
        } else if (rec.hasReply) {
          // Reply was cleared on server
          changed = true;
          return rec.copyWith(clearReply: true);
        }
        return rec;
      }).toList();

      if (changed) {
        await _saveHistory(merged);
      }
      return merged;
    } catch (_) {
      return local;
    }
  }

  static Future<List<MyFeedbackRecord>> markAllRepliesSeen() async {
    final local = await loadHistory();
    if (local.isEmpty) return local;

    var changed = false;
    final updated = local.map((rec) {
      if (!rec.hasUnreadReply) return rec;
      changed = true;
      final stamp = (rec.repliedAt != null && rec.repliedAt!.isNotEmpty)
          ? rec.repliedAt!
          : rec.reply!;
      return rec.copyWith(seenReplyAt: stamp);
    }).toList();

    if (changed) {
      await _saveHistory(updated);
    }
    return updated;
  }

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

    final info = await NativeBridge.getAppInfo();
    final payload = {
      'category': category,
      'message': trimmed,
      'contact': contact.trim(),
      'appVersion': '${info.versionName} (${info.versionCode})',
      'configVersion': configVersion,
      'device': info.sdkInt > 0
          ? '${info.deviceModel} (Android SDK ${info.sdkInt})'
          : info.deviceModel,
    };

    try {
      final resp = await http
          .post(
            Uri.parse(_endpoint),
            headers: const {'Content-Type': 'application/json; charset=utf-8'},
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 10));

      final body =
          jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
      if (resp.statusCode == 200 && body['ok'] == true) {
        final id = (body['id'] as String?)?.trim() ?? '';
        if (id.isNotEmpty) {
          final existing = await loadHistory();
          final next = [
            MyFeedbackRecord(
              id: id,
              category: category,
              message: trimmed,
              createdAt: DateTime.now().toIso8601String(),
            ),
            ...existing.where((r) => r.id != id),
          ];
          await _saveHistory(next);
        }
        return FeedbackSubmitResult(
          ok: true,
          id: id.isEmpty ? null : id,
          message: '已收到你的反馈！作者回复后可在「我的记录」查看',
        );
      }
      return FeedbackSubmitResult(
        ok: false,
        message: (body['error'] as String?) ?? '提交失败（HTTP ${resp.statusCode}）',
      );
    } catch (_) {
      return const FeedbackSubmitResult(
        ok: false,
        message: '网络异常，请检查网络后再试',
      );
    }
  }
}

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

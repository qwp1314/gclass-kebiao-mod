import '../types/feedback_types.dart';

/// 意见反馈历史与提交契约。提交通道（GitHub / 本地）不暴露给 UI。
abstract interface class FeedbackPort {
  Future<List<MyFeedbackRecord>> loadHistory();

  int countUnreadReplies(List<MyFeedbackRecord> list);

  Future<List<MyFeedbackRecord>> refreshReplies();

  Future<List<MyFeedbackRecord>> markAllRepliesSeen();

  Future<FeedbackSubmitResult> submit({
    required String category,
    required String message,
    required String contact,
    required String configVersion,
  });
}

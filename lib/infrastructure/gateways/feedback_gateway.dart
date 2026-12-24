import '../../core/contracts/feedback_port.dart';
import '../../services/feedback_service.dart';

/// 把现有静态 FeedbackService 适配为可注入的 FeedbackPort。
class FeedbackGateway implements FeedbackPort {
  const FeedbackGateway();

  @override
  Future<List<MyFeedbackRecord>> loadHistory() => FeedbackService.loadHistory();

  @override
  int countUnreadReplies(List<MyFeedbackRecord> list) =>
      FeedbackService.countUnreadReplies(list);

  @override
  Future<List<MyFeedbackRecord>> refreshReplies() =>
      FeedbackService.refreshReplies();

  @override
  Future<List<MyFeedbackRecord>> markAllRepliesSeen() =>
      FeedbackService.markAllRepliesSeen();

  @override
  Future<FeedbackSubmitResult> submit({
    required String category,
    required String message,
    required String contact,
    required String configVersion,
  }) =>
      FeedbackService.submit(
        category: category,
        message: message,
        contact: contact,
        configVersion: configVersion,
      );
}

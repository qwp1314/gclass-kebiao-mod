import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../application/app_scope.dart';
import '../../core/contracts/feedback_port.dart';
import '../../core/types/feedback_types.dart';
import 'rubber_segment.dart';

Future<void> showFeedbackSheet(
  BuildContext context, {
  required String configVersion,
  bool openHistoryFirst = false,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _FeedbackSheet(
      configVersion: configVersion,
      openHistoryFirst: openHistoryFirst,
    ),
  );
}

class _FeedbackSheet extends StatefulWidget {
  final String configVersion;
  final bool openHistoryFirst;

  const _FeedbackSheet({
    required this.configVersion,
    this.openHistoryFirst = false,
  });

  @override
  State<_FeedbackSheet> createState() => _FeedbackSheetState();
}

class _FeedbackSheetState extends State<_FeedbackSheet> {
  final _msgController = TextEditingController();
  final _contactController = TextEditingController();

  int _tab = 0; // 0 = submit, 1 = my history & replies
  String _category = 'Bug 反馈';
  bool _submitting = false;
  String? _error;
  List<MyFeedbackRecord> _history = const [];
  late FeedbackPort _feedback;

  @override
  void initState() {
    super.initState();
    _tab = widget.openHistoryFirst ? 1 : 0;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _feedback = AppScope.of(context).feedback;
    if (_history.isEmpty) {
      _loadAndRefreshHistory(markSeenIfOnHistory: _tab == 1);
    }
  }

  @override
  void dispose() {
    _msgController.dispose();
    _contactController.dispose();
    super.dispose();
  }

  Future<void> _loadAndRefreshHistory({
    bool markSeenIfOnHistory = false,
  }) async {
    final cached = await _feedback.loadHistory();
    if (mounted) {
      setState(() {
        _history = cached;
      });
    }
    if (cached.isEmpty) return;

    var latest = await _feedback.refreshReplies();
    if (markSeenIfOnHistory && _tab == 1) {
      latest = await _feedback.markAllRepliesSeen();
    }
    if (mounted) {
      setState(() {
        _history = latest;
      });
    }
  }

  Future<void> _onTabChanged(int nextTab) async {
    setState(() => _tab = nextTab);
    if (nextTab == 1) {
      final marked = await _feedback.markAllRepliesSeen();
      if (mounted) {
        setState(() => _history = marked);
      }
      await _loadAndRefreshHistory(markSeenIfOnHistory: true);
    }
  }

  Future<void> _submit() async {
    setState(() {
      _submitting = true;
      _error = null;
    });

    final result = await _feedback.submit(
      category: _category,
      message: _msgController.text,
      contact: _contactController.text,
      configVersion: widget.configVersion,
    );

    if (!mounted) return;
    setState(() => _submitting = false);

    if (result.ok) {
      _msgController.clear();
      final updated = await _feedback.loadHistory();
      if (!mounted) return;
      setState(() {
        _history = updated;
        _tab = 1;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.message)),
      );
    } else {
      setState(() => _error = result.message);
    }
  }

  Future<void> _copyRecord(MyFeedbackRecord rec) async {
    final text = '[${rec.category}] ${rec.message}';
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已复制到剪贴板')),
    );
  }

  Future<void> _copyAll() async {
    if (_history.isEmpty) return;
    final buffer = StringBuffer();
    for (final rec in _history) {
      buffer.writeln('[${rec.category}] ${_formatLocalTime(rec.createdAt)}');
      buffer.writeln(rec.message);
      buffer.writeln();
    }
    await Clipboard.setData(ClipboardData(text: buffer.toString().trim()));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已复制 ${_history.length} 条反馈')),
    );
  }

  String _formatLocalTime(String iso) {
    final parsed = DateTime.tryParse(iso)?.toLocal();
    if (parsed == null) return '';
    String two(int n) => n.toString().padLeft(2, '0');
    return '${parsed.month}/${parsed.day} ${two(parsed.hour)}:${two(parsed.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final unreadCount = _feedback.countUnreadReplies(_history);
    final historyLabel = unreadCount > 0
        ? '我的记录 ($unreadCount新回复)'
        : (_history.isNotEmpty ? '我的记录 (${_history.length})' : '我的记录');

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.82,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '意见反馈与 Bug 上报',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              '反馈只保存在本机，不联网上传、不跳转浏览器；需要汇总时点记录右侧的复制按钮取走文字即可。',
              style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 14),
            RubberSegment<int>(
              expand: true,
              height: 38,
              fontSize: 13,
              radius: 11,
              inset: 3,
              items: [
                const RubberSegmentItem(value: 0, label: '提交反馈'),
                RubberSegmentItem(value: 1, label: historyLabel),
              ],
              value: _tab,
              onChanged: _onTabChanged,
            ),
            const SizedBox(height: 14),
            Flexible(
              child: _tab == 0
                  ? _buildSubmitForm(scheme)
                  : _buildHistoryList(scheme),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSubmitForm(ColorScheme scheme) {
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          RubberSegment<String>(
            expand: true,
            height: 36,
            fontSize: 12.5,
            radius: 10,
            inset: 3,
            items: const [
              RubberSegmentItem(value: 'Bug 反馈', label: 'Bug 反馈'),
              RubberSegmentItem(value: '功能建议', label: '功能建议'),
              RubberSegmentItem(value: '教务适配', label: '教务适配'),
            ],
            value: _category,
            onChanged: (v) => setState(() => _category = v),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _msgController,
            maxLines: 5,
            maxLength: 1000,
            decoration: InputDecoration(
              hintText: '详细说说你遇到的问题、闪退现象或想要的新功能...',
              filled: true,
              fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _contactController,
            maxLength: 80,
            decoration: InputDecoration(
              hintText: '联系方式（选填，会和反馈一起存在本机）',
              counterText: '',
              filled: true,
              fillColor: scheme.surfaceContainerHighest.withValues(alpha: 0.45),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(
              _error!,
              style: TextStyle(fontSize: 12.5, color: scheme.error),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: _submitting ? null : _submit,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              icon: _submitting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.send_rounded, size: 18),
              label: Text(_submitting ? '正在发送...' : '提交反馈'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryList(ColorScheme scheme) {
    if (_history.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 34),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.mark_chat_unread_outlined,
                size: 36,
                color: scheme.onSurfaceVariant.withValues(alpha: 0.6),
              ),
              const SizedBox(height: 10),
              Text(
                '暂无本机提交记录',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '提交后只存在本机，随时可复制取走',
                style: TextStyle(
                  fontSize: 12,
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.78),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            Text(
              '仅保存在本机 · 共 ${_history.length} 条',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: _copyAll,
              icon: const Icon(Icons.copy_all_rounded, size: 16),
              label: const Text('复制全部'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Flexible(
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: _history.length,
            separatorBuilder: (_, __) => const SizedBox(height: 10),
            itemBuilder: (context, idx) {
              final rec = _history[idx];
              return Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest.withValues(alpha: 0.36),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.35),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: scheme.primary.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: Text(
                            rec.category,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: scheme.primary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _formatLocalTime(rec.createdAt),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          rec.hasReply ? '已回复' : '已存本机',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: rec.hasReply
                                ? const Color(0xFF22C55E)
                                : scheme.onSurfaceVariant,
                          ),
                        ),
                        IconButton(
                          onPressed: () => _copyRecord(rec),
                          icon: const Icon(Icons.copy_rounded, size: 16),
                          visualDensity: VisualDensity.compact,
                          padding: EdgeInsets.zero,
                          constraints: const BoxConstraints(
                            minWidth: 28,
                            minHeight: 24,
                          ),
                          tooltip: '复制这条反馈',
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      rec.message,
                      style: const TextStyle(fontSize: 13.5, height: 1.55),
                    ),
                    if (rec.hasReply) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color:
                              const Color(0xFF10B981).withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(
                            color:
                                const Color(0xFF10B981).withValues(alpha: 0.32),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                const Icon(
                                  Icons.verified_rounded,
                                  size: 14,
                                  color: Color(0xFF34D399),
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  '作者回复${rec.repliedAt != null && rec.repliedAt!.isNotEmpty ? ' · ${_formatLocalTime(rec.repliedAt!)}' : ''}',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF34D399),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 5),
                            Text(
                              rec.reply!,
                              style: const TextStyle(
                                fontSize: 13,
                                height: 1.55,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import '../../models/app_config.dart';
import '../../models/course.dart';
import '../../models/exam.dart';
import '../widgets/metaballs_loading.dart';

class SyncPayload {
  final List<CourseItem> courses;
  final List<UnslottedCourse> unslottedCourses;
  final List<ExamItem> exams;
  final bool examsFound;
  final String? semesterName;
  final String? semesterStartMonday;
  final int? totalWeeks;
  final int? currentWeek;
  final List<BellPeriod> bellSchedule;

  const SyncPayload({
    required this.courses,
    required this.unslottedCourses,
    this.exams = const [],
    this.examsFound = false,
    this.semesterName,
    this.semesterStartMonday,
    this.totalWeeks,
    this.currentWeek,
    this.bellSchedule = const [],
  });
}

class WebViewSyncScreen extends StatefulWidget {
  final AppRemoteConfig config;
  final String parserScript;
  final bool isRefreshMode;

  const WebViewSyncScreen({
    super.key,
    required this.config,
    required this.parserScript,
    this.isRefreshMode = false,
  });

  @override
  State<WebViewSyncScreen> createState() => _WebViewSyncScreenState();
}

class _WebViewSyncScreenState extends State<WebViewSyncScreen> {
  InAppWebViewController? _controller;
  Timer? _probeTimer;
  Timer? _slowFallbackTimer;

  String _statusTitle = '正在连接教务系统';
  String _statusSubtitle = '全程在本机后台解析，不上传账号密码';
  bool _hideWebViewWithMetaBalls = true;
  bool _userForcedWebViewVisible = false;
  bool _showSlowFallbackButton = false;
  bool _syncCompleted = false;
  bool _unmountWebView = false;
  bool _isExitingCover = false;
  // WebView 挂在稳定 key 上：任何 setState 都不许把 PlatformView 重建掉
  final GlobalKey _webViewKey = GlobalKey();
  // DONE 之前连续等到页面真正画出表格再撤 Cover，避免撤早了露出半张白页
  int _doneGuardTicks = 0;
  bool _finished = false;
  double _loadProgress = 0;

  String? _detectedSemesterName;
  String? _detectedStartMonday;
  int? _detectedTotalWeeks;
  int? _detectedCurrentWeek;
  List<BellPeriod> _detectedBellSchedule = const [];

  String? _lastRedirectedTarget;
  DateTime? _lastRedirectAt;
  int _waitingHomepageTicks = 0;

  String get _initialUrl => widget.isRefreshMode
      ? (widget.config.urls.pcCasLoginUrl.isNotEmpty
          ? widget.config.urls.pcCasLoginUrl
          : widget.config.urls.entryUrl)
      : widget.config.urls.entryUrl;

  @override
  void initState() {
    super.initState();
    _statusTitle = widget.isRefreshMode ? '正在后台刷新课表' : '正在连接统一身份认证';
    if (kIsWeb) {
      _runWebPreviewDemoSync();
    } else {
      _armSlowFallbackTimer();
    }
  }

  /// On Flutter Web (VS Code Chrome preview), cross-origin iframes cannot scrape
  /// vpn.gdbtu.edu.cn directly, so we play the full real MetaBalls -> green
  /// checkmark flow and return realistic GDBTU preview data for UI testing.
  Future<void> _runWebPreviewDemoSync() async {
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    if (!mounted || _finished) return;
    setState(() {
      _statusTitle = '已识别当前第 15 周';
      _statusSubtitle = 'Chrome 预览模式：正在载入模拟课表...';
    });
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    if (!mounted || _finished) return;
    _finished = true;
    setState(() {
      _syncCompleted = true;
      _statusTitle = '同步完成';
      _statusSubtitle = '已载入 8 条模拟排课（真机 APK 将连接学校真实教务）';
    });
    await Future<void>.delayed(const Duration(milliseconds: 1050));
    if (!mounted) return;
    final allWeeks = List.generate(18, (i) => i + 1);
    final demoCourses = [
      CourseItem.fromParserJson({
        'name': '前端开发技术（JsJq）',
        'teacher': '郭源',
        'dayOfWeek': 1,
        'startPeriod': 1,
        'endPeriod': 2,
        'weeks': allWeeks,
        'weeksText': '1-18周',
        'location': '明辨楼302 软件体系架构设计实训室',
        'courseType': '初修',
        'credits': '4.0',
      }),
      CourseItem.fromParserJson({
        'name': '前端开发技术（JsJq）',
        'teacher': '郭源',
        'dayOfWeek': 1,
        'startPeriod': 3,
        'endPeriod': 4,
        'weeks': allWeeks,
        'weeksText': '1-18周',
        'location': '明辨楼302 软件体系架构设计实训室',
        'courseType': '初修',
        'credits': '4.0',
      }),
      CourseItem.fromParserJson({
        'name': '高等数学A（一）',
        'teacher': '梁拯',
        'dayOfWeek': 1,
        'startPeriod': 3,
        'endPeriod': 4,
        'weeks': allWeeks,
        'weeksText': '1-18周',
        'location': '致知楼410',
        'courseType': '重修',
        'credits': '4.0',
      }),
      CourseItem.fromParserJson({
        'name': '大学英语（三）',
        'teacher': '赵老师',
        'dayOfWeek': 1,
        'startPeriod': 5,
        'endPeriod': 6,
        'weeks': allWeeks,
        'weeksText': '1-18周',
        'location': '信义楼304',
        'courseType': '初修',
        'credits': '3.0',
      }),
      CourseItem.fromParserJson({
        'name': '马克思主义基本原理',
        'teacher': '李老师',
        'dayOfWeek': 2,
        'startPeriod': 1,
        'endPeriod': 2,
        'weeks': allWeeks,
        'weeksText': '1-18周',
        'location': '致知楼205',
        'courseType': '初修',
        'credits': '3.0',
      }),
      CourseItem.fromParserJson({
        'name': '数据结构与算法分析',
        'teacher': '陈老师',
        'dayOfWeek': 2,
        'startPeriod': 3,
        'endPeriod': 4,
        'weeks': allWeeks,
        'weeksText': '1-18周',
        'location': '明辨楼404 信息安全实训室',
        'courseType': '初修',
        'credits': '4.0',
      }),
      CourseItem.fromParserJson({
        'name': '高等数学A（一）',
        'teacher': '梁拯',
        'dayOfWeek': 4,
        'startPeriod': 3,
        'endPeriod': 4,
        'weeks': allWeeks,
        'weeksText': '1-18周',
        'location': '信义楼405',
        'courseType': '重修',
        'credits': '4.0',
      }),
      CourseItem.fromParserJson({
        'name': '大学英语（三）',
        'teacher': '赵老师',
        'dayOfWeek': 5,
        'startPeriod': 1,
        'endPeriod': 2,
        'weeks': allWeeks,
        'weeksText': '1-18周',
        'location': '信义楼304',
        'courseType': '初修',
        'credits': '3.0',
      }),
    ];
    Navigator.of(context).pop(
      SyncPayload(
        courses: demoCourses,
        unslottedCourses: const [
          UnslottedCourse(
            name: '大学美育',
            courseCode: '0006210',
            credits: '1.0',
            timeLocation: '1-16周',
          ),
        ],
        semesterName: '2026-2027学年第一学期',
        semesterStartMonday: '2026-08-31',
        totalWeeks: 20,
        examsFound: true,
        exams: [
          ExamItem.fromParserJson({
            'subject': '高等数学A（一）',
            'date': '2026-12-29',
            'startTime': '08:30',
            'endTime': '10:30',
            'location': '致知楼410',
            'seat': '23',
          }),
          ExamItem.fromParserJson({
            'subject': '大学英语（三）',
            'date': '2026-12-29',
            'startTime': '14:30',
            'endTime': '16:30',
            'location': '信义楼304',
            'seat': '07',
          }),
          ExamItem.fromParserJson({
            'subject': '前端开发技术（JsJq）',
            'date': '2026-12-31',
            'startTime': '09:00',
            'endTime': '11:00',
            'location': '明辨楼302',
            'seat': '15',
          }),
          ExamItem.fromParserJson({
            'subject': '大学美育',
            'date': '2027-01-05',
            'startTime': '14:30',
            'endTime': '16:00',
            'location': '线上考试 · 学习通',
            'seat': '',
          }),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _probeTimer?.cancel();
    _slowFallbackTimer?.cancel();
    super.dispose();
  }

  void _armSlowFallbackTimer() {
    _slowFallbackTimer?.cancel();
    _showSlowFallbackButton = false;
    _slowFallbackTimer = Timer(const Duration(seconds: 12), () {
      if (mounted && _hideWebViewWithMetaBalls && !_finished) {
        setState(() => _showSlowFallbackButton = true);
      }
    });
  }

  bool _isAllowedHost(WebUri? uri) {
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    return widget.config.urls.allowedScriptHosts
        .any((allowed) => host == allowed.toLowerCase());
  }

  List<BellPeriod> _parseBellSchedule(dynamic raw) {
    if (raw is! List) return const [];
    final out = <BellPeriod>[];
    for (final item in raw) {
      if (item is Map) {
        try {
          final b = BellPeriod.fromJson(Map<String, dynamic>.from(item));
          if (b.period > 0 && b.start.isNotEmpty && b.end.isNotEmpty) out.add(b);
        } catch (_) {}
      }
    }
    out.sort((a, b) => a.period.compareTo(b.period));
    return out;
  }

  void _captureSyncMetadata(Map<String, dynamic> state) {
    final sem = (state['semesterName'] as String?)?.trim();
    if (sem != null && sem.isNotEmpty) _detectedSemesterName = sem;
    final start = (state['semesterStartMonday'] as String?)?.trim();
    if (start != null && start.isNotEmpty) _detectedStartMonday = start;
    final weeks = (state['totalWeeks'] as num?)?.toInt();
    if (weeks != null && weeks > 0) _detectedTotalWeeks = weeks;
    final cw = (state['currentWeek'] as num?)?.toInt();
    if (cw != null && cw > 0) _detectedCurrentWeek = cw;
    final bell = _parseBellSchedule(state['bellSchedule']);
    if (bell.isNotEmpty) _detectedBellSchedule = bell;
  }

  String _formatExamDebug(dynamic raw) {
    if (raw is! Map) return '$raw';
    final m = Map<String, dynamic>.from(raw);
    final b = StringBuffer();
    b.writeln('地址: ${m['href'] ?? ''}');
    b.writeln('匹配菜单: ${m['menuMatched'] ?? '(无)'}  点击成功: ${m['menuClicked']}');
    b.writeln('切标签: ${m['tabClicked']} (候选${m['tabCandidates'] ?? 0})  点检索: ${m['searchClicked']}  等待${m['ticks'] ?? 0}轮');
    final menus = (m['menus'] as List?) ?? const [];
    b.writeln('菜单列表: ${menus.join(' / ')}');
    final docs = (m['docs'] as List?) ?? const [];
    for (var i = 0; i < docs.length; i++) {
      final d = docs[i];
      if (d is! Map) continue;
      b.writeln('');
      b.writeln('[文档$i] ${d['t'] ?? ''} 表:${d['tb']} 框:${d['fr']}');
      b.writeln('URL: ${d['u'] ?? ''}');
      b.writeln('文字: ${d['x'] ?? ''}');
    }
    return b.toString();
  }

  void _startPolling() {
    _probeTimer?.cancel();
    _probeTimer = Timer.periodic(
      const Duration(milliseconds: 900),
      (_) => _probePage(),
    );
  }

  Future<void> _navigateOnce(String url, String title, String subtitle) async {
    final now = DateTime.now();
    if (_lastRedirectedTarget == url &&
        _lastRedirectAt != null &&
        now.difference(_lastRedirectAt!).inSeconds < 5) {
      return;
    }
    _lastRedirectedTarget = url;
    _lastRedirectAt = now;
    if (mounted) {
      setState(() {
        _hideWebViewWithMetaBalls = true;
        _statusTitle = title;
        _statusSubtitle = subtitle;
      });
    }
    await _controller?.loadUrl(urlRequest: URLRequest(url: WebUri(url)));
  }

  Future<void> _probePage({bool manualTrigger = false}) async {
    if (_finished || _controller == null) return;
    final currentUri = await _controller!.getUrl();
    if (!_isAllowedHost(currentUri)) return;

    try {
      final hasParser = await _controller!.evaluateJavascript(
        source: 'Boolean(window.__GDBTU_PARSER__)',
      );
      if (hasParser != true) {
        await _controller!.evaluateJavascript(source: widget.parserScript);
      }

      final configJson = jsonEncode(widget.config.toJson());
      // 'all' 模式：课表解析完成后继续读取「课程考试 → 考试安排表」。
      final rawResult = await _controller!.evaluateJavascript(
        source:
            'JSON.stringify(window.__GDBTU_PARSER__.probeWebViewState($configJson, \'all\'))',
      );
      if (rawResult == null || rawResult is! String) return;

      final state = jsonDecode(rawResult) as Map<String, dynamic>;
      final stage = state['stage'] as String? ?? 'LOADING';

      if (!mounted || _finished) return;

      switch (stage) {
        case 'LOGIN_REQUIRED':
          // Reveal WebView ONLY while the student needs to log in
          if (_hideWebViewWithMetaBalls) {
            setState(() {
              _hideWebViewWithMetaBalls = false;
              _userForcedWebViewVisible = false;
              _statusTitle = widget.isRefreshMode
                  ? '登录态已过期，请重新登录统一身份认证'
                  : '请登录统一身份认证，登录后后台自动同步';
            });
          }
          break;

        case 'NAVIGATE':
          final target = state['url'] as String?;
          if (target != null && target.isNotEmpty) {
            _armSlowFallbackTimer();
            await _navigateOnce(
              target,
              '登录成功，正在进入教务系统',
              '已切入后台同步，无需任何手动操作',
            );
          }
          break;

        case 'CALENDAR_READY_NAVIGATE':
          final cal = state['calendar'] as Map<String, dynamic>?;
          if (cal != null) _captureSyncMetadata(cal);
          final wk = _detectedCurrentWeek;
          final target = state['url'] as String?;
          setState(() {
            _hideWebViewWithMetaBalls = true;
            _statusTitle = wk != null ? '已识别当前第 $wk 周' : '已读取本学期校历';
            _statusSubtitle = '正在后台拉取整学期课程表...';
          });
          if (target != null && target.isNotEmpty) {
            await _navigateOnce(
              target,
              _statusTitle,
              _statusSubtitle,
            );
          }
          break;

        case 'WAITING_HOMEPAGE':
          _waitingHomepageTicks++;
          setState(() {
            _hideWebViewWithMetaBalls = true;
            _statusTitle = '正在读取校历与当前教学周';
            _statusSubtitle = '后台处理中，通常仅需 1~2 秒';
          });
          if (_waitingHomepageTicks >= 5) {
            final fallbackUrl = state['fallbackUrl'] as String?;
            if (fallbackUrl != null && fallbackUrl.isNotEmpty) {
              await _navigateOnce(
                fallbackUrl,
                '正在进入个人课表',
                '后台解析整学期排课数据...',
              );
            }
          }
          break;

        case 'WAITING_REPORT':
          setState(() {
            _hideWebViewWithMetaBalls = true;
            _statusTitle = '正在后台解析整学期课表';
            _statusSubtitle = '马上完成，轻触屏幕可与流体互动';
          });
          break;

        case 'WAITING_EXAM':
          setState(() {
            _hideWebViewWithMetaBalls = true;
            _statusTitle = '正在后台读取考试安排';
            _statusSubtitle = '课表已就绪，正在补全教务考试信息';
          });
          break;

        case 'EXAM_NAVIGATE':
          final examTarget = state['url'] as String?;
          if (examTarget != null && examTarget.isNotEmpty) {
            await _navigateOnce(
              examTarget,
              '正在后台读取考试安排',
              '课表已就绪，正在打开考试安排表',
            );
          }
          break;

        case 'WAITING_EXAMS':
          final prog = state['progress'];
          String examMsg = '';
          if (prog is Map) {
            examMsg = '${prog['message'] ?? ''}';
            // 注意：不要把考试抓取进度里的学期名写进 _detectedSemesterName，
            // 抓取会遍历所有学期，最后停在最旧学期，失败时会污染课表学期名。
          }
          setState(() {
            _hideWebViewWithMetaBalls = true;
            _statusTitle = '正在后台读取考试安排';
            _statusSubtitle =
                examMsg.isNotEmpty ? examMsg : '课表已就绪，正在补全教务考试信息';
          });
          break;

        case 'EXAM_ERROR':
        case 'EXAM_DONE':
        case 'DONE':
          final examStageError =
              stage == 'EXAM_ERROR' ? '${state['error'] ?? '未知错误'}' : '';
          // 解析器读到数据 ≠ 页面已经画好。iframe / 表格常常晚一拍，
          // Cover 在这里撤早了就是「画面消失一下再出现」。
          // 先确认页面上真的有表格，连续等不到就放行，避免死等。
          int tableCount = 0;
          try {
            final probe = await _controller!.evaluateJavascript(
              source: "document.querySelectorAll('table').length",
            );
            tableCount = probe is num
                ? probe.toInt()
                : int.tryParse('${probe ?? 0}') ?? 0;
          } catch (_) {
            tableCount = 0;
          }
          final rawStageExams = state['exams'] as List<dynamic>?;
          final examsParsed = stage == 'EXAM_DONE' ||
              (rawStageExams != null && rawStageExams.isNotEmpty);
          if (tableCount < 2 && _doneGuardTicks < 3 && !examsParsed) {
            _doneGuardTicks++;
            if (mounted) {
              setState(() {
                _hideWebViewWithMetaBalls = true;
                _statusTitle = '正在等课表渲染完成';
                _statusSubtitle = '马上就好，稍候一下';
              });
            }
            return;
          }

          final rawCourses = (state['courses'] as List<dynamic>?) ?? const [];
          final rawUnslotted =
              (state['unslottedCourses'] as List<dynamic>?) ?? const [];
          final courses = rawCourses
              .map((e) => CourseItem.fromParserJson(e as Map<String, dynamic>))
              .toList();
          final unslotted = rawUnslotted
              .map((e) => UnslottedCourse.fromJson(e as Map<String, dynamic>))
              .toList();
          final rawExams = (state['exams'] as List<dynamic>?) ?? const [];
          final exams = rawExams
              .whereType<Map<String, dynamic>>()
              .map(ExamItem.fromParserJson)
              .where((e) => e.subject.isNotEmpty && e.dateOnly != null)
              .toList();
          // 只有全部学期/轮次都检索成功才算读全：部分失败（EXAM_ERROR 带
          // 部分数据、或 EXAM_DONE 但 failedRounds>0）时 examsFound=false，
          // 合并层保留上次同步的考试，避免失败轮次的旧考试被全量替换删掉。
          final failedRounds =
              (state['failedRounds'] as num?)?.toInt() ?? 0;
          final examsFound = stage == 'EXAM_DONE' && failedRounds == 0;

          if (courses.isEmpty && unslotted.isEmpty) {
            if (stage != 'DONE') {
              // 考试阶段说明课表已解析过、靠 sessionStorage 回挂；回挂丢失时
              // courses 为空，继续轮询只会反复命中同一结果卡死。直接结束本次
              // 同步（不落盘、不覆盖旧数据），让用户重新同步。
              _finished = true;
              _probeTimer?.cancel();
              _slowFallbackTimer?.cancel();
              if (mounted) {
                await showDialog<void>(
                  context: context,
                  builder: (dialogCtx) => AlertDialog(
                    title: const Text('同步未完成', style: TextStyle(fontSize: 16)),
                    content: const Text('课表数据在读取考试安排时丢失，本次同步未保存，请重新同步。'),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.of(dialogCtx).pop(),
                        child: const Text('知道了'),
                      ),
                    ],
                  ),
                );
                if (mounted) Navigator.of(context).pop();
              }
              return;
            }
            if (manualTrigger && mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('当前页面未检测到课程数据，请确认已打开个人课表页')),
              );
            }
            return;
          }

          _finished = true;
          _probeTimer?.cancel();
          _slowFallbackTimer?.cancel();
          _captureSyncMetadata(state);
          final semName = _detectedSemesterName;

          // Blank the DOM and completely unmount the Android PlatformView WebView
          // immediately when the green checkmark appears (950ms BEFORE pop()),
          // so the route exit animation never flashes the school portal page.
          final activeController = _controller;
          _controller = null;
          if (activeController != null) {
            try {
              await activeController.evaluateJavascript(
                source:
                    "document.documentElement.style.visibility='hidden';document.documentElement.style.background='#0E1117';",
              );
            } catch (_) {}
          }

          // 考试未读全时弹出提示（保留上次同步的考试），方便截图定位。
          if (!examsFound &&
              mounted &&
              (examStageError.isNotEmpty ||
                  failedRounds > 0 ||
                  state['examDebug'] != null)) {
            final debugText = examStageError.isNotEmpty
                ? '读取失败：$examStageError\n已保留上次同步的考试安排。'
                : failedRounds > 0
                    ? '有 $failedRounds 个考试轮次未检索成功，已保留上次同步的考试安排，未用本次不完整数据覆盖。'
                    : _formatExamDebug(state['examDebug']);
            await showDialog<void>(
              context: context,
              builder: (dialogCtx) => AlertDialog(
                title: const Text('未读到考试安排', style: TextStyle(fontSize: 16)),
                content: SizedBox(
                  width: double.maxFinite,
                  child: SingleChildScrollView(
                    child: SelectableText(
                      debugText,
                      style: const TextStyle(fontSize: 11, height: 1.35),
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(dialogCtx).pop(),
                    child: const Text('知道了'),
                  ),
                ],
              ),
            );
          }

          // Morph MetaBalls fluid into an emerald green checkmark before popping
          if (mounted) {
            HapticFeedback.mediumImpact();
            setState(() {
              _hideWebViewWithMetaBalls = true;
              _userForcedWebViewVisible = false;
              _showSlowFallbackButton = false;
              _unmountWebView = true;
              _syncCompleted = true;
              _statusTitle = '同步完成';
              _statusSubtitle = '已读取 ${courses.length} 条排课，正在打开课表';
            });
            await Future<void>.delayed(const Duration(milliseconds: 950));
          }

          if (mounted) {
            Navigator.of(context).pop(
              SyncPayload(
                courses: courses,
                unslottedCourses: unslotted,
                exams: exams,
                examsFound: examsFound,
                semesterName: semName,
                semesterStartMonday: _detectedStartMonday,
                totalWeeks: _detectedTotalWeeks,
                currentWeek: _detectedCurrentWeek,
                bellSchedule: _detectedBellSchedule,
              ),
            );
          }
          break;

        default:
          if (manualTrigger && mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('请先完成登录并等待同步完成')),
            );
          }
      }
    } catch (_) {
      // Page might be mid-navigation; next poll tick will retry safely
    }
  }

  Future<void> _clearCookiesAndRestart() async {
    // 先把遮罩盖上再清 Cookie，否则「清 Cookie → 白屏 → 重载」会裸闪一下。
    _lastRedirectedTarget = null;
    _waitingHomepageTicks = 0;
    _doneGuardTicks = 0;
    _isExitingCover = false;
    _finished = false;
    if (mounted) {
      setState(() {
        _hideWebViewWithMetaBalls = true;
        _userForcedWebViewVisible = false;
        _loadProgress = 0;
        _statusTitle = '已清除登录态，正在重新打开统一身份认证';
        _statusSubtitle = '马上就好';
      });
    }
    await CookieManager.instance().deleteAllCookies();
    await _controller?.loadUrl(
      urlRequest: URLRequest(url: WebUri(widget.config.urls.entryUrl)),
    );
    // 重载期间继续轮询，页面就绪后由 LOGIN_REQUIRED / NAVIGATE / DONE 分支自然撤遮罩
    _startPolling();
  }

  Future<void> _exitCleanlyFromCover() async {
    if (_isExitingCover || _syncCompleted) return;
    _isExitingCover = true;
    _finished = true;
    _probeTimer?.cancel();
    _slowFallbackTimer?.cancel();
    _controller = null;
    if (mounted) {
      setState(() => _unmountWebView = true);
    }
    await Future<void>.delayed(const Duration(milliseconds: 60));
    if (mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final showCover = _hideWebViewWithMetaBalls && !_userForcedWebViewVisible;
    final coverBgColor =
        isDark ? const Color(0xFF0E1117) : const Color(0xFF0F172A);

    return PopScope(
      canPop: !showCover && !_syncCompleted,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop || _syncCompleted) return;
        _exitCleanlyFromCover();
      },
      child: Scaffold(
        backgroundColor: showCover ? coverBgColor : null,
        appBar: AppBar(
          automaticallyImplyLeading: !_syncCompleted,
          title: Text(widget.isRefreshMode ? '刷新课表' : '同步教务课表'),
          actions: _syncCompleted
              ? const []
              : [
                  if (!showCover)
                    IconButton(
                      tooltip: '手动提取当前页',
                      icon: const Icon(Icons.download_done_rounded),
                      onPressed: () => _probePage(manualTrigger: true),
                    ),
                  PopupMenuButton<String>(
                    onSelected: (value) {
                      if (value == 'reload') {
                        _controller?.reload();
                      } else if (value == 'clear') {
                        _clearCookiesAndRestart();
                      } else if (value == 'toggle_web') {
                        setState(() => _userForcedWebViewVisible =
                            !_userForcedWebViewVisible);
                      }
                    },
                    itemBuilder: (_) => [
                      const PopupMenuItem(
                          value: 'reload', child: Text('重新加载')),
                      const PopupMenuItem(
                          value: 'clear', child: Text('切换账号（清除登录态）')),
                      PopupMenuItem(
                        value: 'toggle_web',
                        child: Text(showCover ? '查看后台原网页' : '切回流体加载页'),
                      ),
                    ],
                  ),
                ],
        ),
        body: Stack(
          children: [
            // Underlying live WebView (unmounted immediately on DONE/exit so PlatformView never flashes)
            if (!_unmountWebView)
              Column(
                children: [
                  // 顶部条 + 进度条固定占一个槽位：显隐只改内容不改子树结构，
                  // 否则 Column 子节点下标变动会让下面的 PlatformView 重建。
                  SizedBox(
                    width: double.infinity,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                  if (!showCover)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 10),
                      color: scheme.primaryContainer,
                      child: Row(
                        children: [
                          Icon(
                            Icons.verified_user_outlined,
                            size: 18,
                            color: scheme.onPrimaryContainer,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _statusTitle,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: scheme.onPrimaryContainer,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (!showCover && _loadProgress > 0 && _loadProgress < 1)
                    LinearProgressIndicator(value: _loadProgress, minHeight: 2),
                      ],
                    ),
                  ),
                  if (!kIsWeb)
                    Expanded(
                      child: InAppWebView(
                        key: _webViewKey,
                        initialUrlRequest:
                            URLRequest(url: WebUri(_initialUrl)),
                        initialSettings: InAppWebViewSettings(
                          javaScriptEnabled: true,
                          domStorageEnabled: true,
                          thirdPartyCookiesEnabled: true,
                          sharedCookiesEnabled: true,
                          supportMultipleWindows: true,
                          javaScriptCanOpenWindowsAutomatically: true,
                          useWideViewPort: true,
                          loadWithOverviewMode: true,
                        ),
                        onWebViewCreated: (controller) {
                          _controller = controller;
                          _startPolling();
                        },
                        onProgressChanged: (_, progress) {
                          if (mounted) {
                            setState(() => _loadProgress = progress / 100.0);
                          }
                        },
                        onLoadStop: (_, __) => _probePage(),
                        onCreateWindow: (controller, action) async {
                          final target = action.request.url;
                          if (target != null) {
                            await controller.loadUrl(
                              urlRequest: URLRequest(url: target),
                            );
                          }
                          return false;
                        },
                      ),
                    ),
                ],
              ),

            // Full-screen React Bits MetaBalls background-sync cover
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !showCover,
                child: AnimatedOpacity(
                  opacity: showCover ? 1.0 : 0.0,
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                  child: Container(
                    color: coverBgColor,
                    child: SafeArea(
                      child: Column(
                        children: [
                          const Spacer(),
                          SizedBox(
                            height: 230,
                            width: 260,
                            child: MetaBallsCanvas(
                              color: Colors.white,
                              successColor: const Color(0xFF22C55E),
                              completed: _syncCompleted,
                              ballCount: 15,
                              speed: 0.34,
                              animationSize: 44,
                              clumpFactor: 0.78,
                              stickiness: 0.5,
                              stretch: 0.5,
                              wobble: 0.5,
                              cursorBallSize: 2.4,
                              clickBurst: true,
                              intro: true,
                            ),
                          ),
                          const SizedBox(height: 12),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 28),
                            child: Column(
                              children: [
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 220),
                                  child: Text(
                                    _statusTitle,
                                    key: ValueKey(_statusTitle),
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 19,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.2,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 8),
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 220),
                                  child: Text(
                                    _statusSubtitle,
                                    key: ValueKey(_statusSubtitle),
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color:
                                          Colors.white.withValues(alpha: 0.65),
                                      fontSize: 13.5,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          if (_showSlowFallbackButton)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 18),
                              child: TextButton(
                                onPressed: () => setState(
                                  () => _userForcedWebViewVisible = true,
                                ),
                                child: Text(
                                  '加载较慢？点此查看教务原网页',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.72),
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                            )
                          else
                            const SizedBox(height: 44),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

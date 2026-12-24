import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../application/app_scope.dart';
import '../widgets/aurora_background.dart';

class CreatorScreen extends StatelessWidget {
  final String versionLabel;

  const CreatorScreen({
    super.key,
    required this.versionLabel,
  });

  static const String _siteUrl = 'https://arousx.fun';
  static const String _githubUrl = 'https://github.com/ArousX';

  Future<void> _openOrCopy(
      BuildContext context, String url, String label) async {
    final opened = await AppScope.of(context).platform.openExternalUrl(url);
    if (!opened && context.mounted) {
      await Clipboard.setData(ClipboardData(text: url));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已复制$label链接：$url')),
        );
      }
    }
  }

  Future<void> _copyOnly(BuildContext context, String url, String label) async {
    await Clipboard.setData(ClipboardData(text: url));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已复制$label：$url')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;

    return Stack(
      children: [
        Positioned.fill(
          child: ColoredBox(color: Theme.of(context).scaffoldBackgroundColor),
        ),
        Positioned.fill(
          child: AuroraBackground(
            colorStops: const [
              Color(0xFF10B981),
              Color(0xFF3B82F6),
              Color(0xFFFFFFFF),
            ],
            amplitude: 0.9,
            blend: 0.55,
            heightFraction: 0.45,
            speed: 0.9,
            glow: 0.6,
            opacity: isDark ? 0.85 : 0.6,
            lightMode: !isDark,
          ),
        ),
        Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(title: const Text('关于制作者')),
          body: ListView(
            physics: const BouncingScrollPhysics(
              parent: AlwaysScrollableScrollPhysics(),
            ),
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 36),
            children: [
              // Creator Avatar & Signature Hero
              Container(
                padding: const EdgeInsets.fromLTRB(22, 26, 22, 22),
                decoration: BoxDecoration(
                  color: Theme.of(context).cardTheme.color?.withValues(
                        alpha: isDark ? 0.86 : 0.94,
                      ),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: isDark
                        ? Colors.white.withValues(alpha: 0.1)
                        : Colors.black.withValues(alpha: 0.06),
                  ),
                ),
                child: Column(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(26),
                        gradient: const LinearGradient(
                          colors: [
                            Color(0xFF10B981),
                            Color(0xFF3B82F6),
                            Color(0xFF8B5CF6),
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color:
                                const Color(0xFF3B82F6).withValues(alpha: 0.28),
                            blurRadius: 20,
                            offset: const Offset(0, 8),
                          ),
                        ],
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(22),
                        child: SizedBox(
                          width: 96,
                          height: 96,
                          child: Image.asset(
                            'assets/images/creator_avatar.png',
                            fit: BoxFit.cover,
                            filterQuality: FilterQuality.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Text(
                      'ArousX',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primaryContainer.withValues(alpha: 0.42),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '只是一个校内的普通学生',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color:
                              isDark ? const Color(0xFFBFDBFE) : scheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      '因为平时受够了查课表反复登录和加载转圈，顺手做了这款无广告、断网秒开的轻量课表。如果你觉得好用，欢迎分享给身边的同学。',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13.5,
                        height: 1.6,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 8),
                child: Text(
                  '个人主页与代码',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              Card(
                child: Column(
                  children: [
                    ListTile(
                      leading: const SizedBox(
                        width: 38,
                        height: 38,
                        child: CustomPaint(painter: _ArousxLogoPainter()),
                      ),
                      title: const Text(
                        '个人官网',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: const Text(_siteUrl),
                      trailing: IconButton(
                        tooltip: '复制官网链接',
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        onPressed: () => _copyOnly(context, _siteUrl, '官网链接'),
                      ),
                      onTap: () => _openOrCopy(context, _siteUrl, '个人官网'),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const SizedBox(
                        width: 38,
                        height: 38,
                        child: CustomPaint(painter: _GitHubOctocatPainter()),
                      ),
                      title: const Text(
                        'GitHub 主页',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: const Text(_githubUrl),
                      trailing: IconButton(
                        tooltip: '复制 GitHub 链接',
                        icon: const Icon(Icons.copy_rounded, size: 18),
                        onPressed: () =>
                            _copyOnly(context, _githubUrl, 'GitHub 链接'),
                      ),
                      onTap: () =>
                          _openOrCopy(context, _githubUrl, 'GitHub 主页'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.shield_outlined, size: 18),
                          SizedBox(width: 8),
                          Text(
                            '隐私与离线承诺',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'GClass不设账号体系、不植入广告、不上传你的教务账号、密码或个人课表。联网仅用于官方教务同步、解析规则热更新、版本更新检测与你主动提交的反馈。',
                        style: TextStyle(
                          fontSize: 13,
                          height: 1.55,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        '当前版本：GClass $versionLabel',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant.withValues(alpha: 0.8),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Exact vector mark of arousx.fun (`viewBox 0 0 36 36`):
/// `#0B0E17` rounded box + `#EDEDED` outer A + `#38BDF8` sky-blue inner chevron.
class _ArousxLogoPainter extends CustomPainter {
  const _ArousxLogoPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 36.0;
    final sy = size.height / 36.0;
    canvas.save();
    canvas.scale(sx, sy);

    final rect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(1, 1, 34, 34),
      const Radius.circular(9),
    );
    canvas.drawRRect(rect, Paint()..color = const Color(0xFF0B0E17));
    canvas.drawRRect(
      rect,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.22)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    final outerA = Path()
      ..moveTo(9.5, 26.5)
      ..lineTo(17.2, 9.5)
      ..quadraticBezierTo(18.0, 8.3, 18.8, 9.5)
      ..lineTo(26.5, 26.5);
    canvas.drawPath(
      outerA,
      Paint()
        ..color = const Color(0xFFEDEDED)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    final innerChevron = Path()
      ..moveTo(12.2, 21.5)
      ..lineTo(18.0, 16.2)
      ..lineTo(23.8, 21.5);
    canvas.drawPath(
      innerChevron,
      Paint()
        ..color = const Color(0xFF38BDF8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Official GitHub Octocat mark inside a sleek `#181717` rounded square.
class _GitHubOctocatPainter extends CustomPainter {
  const _GitHubOctocatPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 36.0;
    final sy = size.height / 36.0;
    canvas.save();
    canvas.scale(sx, sy);

    final rect = RRect.fromRectAndRadius(
      const Rect.fromLTWH(1, 1, 34, 34),
      const Radius.circular(9),
    );
    canvas.drawRRect(rect, Paint()..color = const Color(0xFF181717));
    canvas.drawRRect(
      rect,
      Paint()
        ..color = Colors.white.withValues(alpha: 0.18)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );

    // Official 24x24 GitHub Octocat path centered inside 36x36 (offset 6,6)
    canvas.translate(6.0, 6.2);
    final p = Path()
      ..moveTo(12.0, 0.297)
      ..cubicTo(5.37, 0.297, 0.0, 5.67, 0.0, 12.297)
      ..cubicTo(0.0, 17.6, 3.438, 22.097, 8.205, 23.682)
      ..cubicTo(8.805, 23.795, 9.025, 23.424, 9.025, 23.105)
      ..cubicTo(9.025, 22.82, 9.015, 22.065, 9.01, 21.065)
      ..cubicTo(5.672, 21.789, 4.968, 19.455, 4.968, 19.455)
      ..cubicTo(4.422, 18.07, 3.633, 17.7, 3.633, 17.7)
      ..cubicTo(2.546, 16.956, 3.717, 16.971, 3.717, 16.971)
      ..cubicTo(4.922, 17.055, 5.555, 18.207, 5.555, 18.207)
      ..cubicTo(6.625, 20.042, 8.364, 19.512, 9.05, 19.205)
      ..cubicTo(9.158, 18.429, 9.467, 17.9, 9.81, 17.6)
      ..cubicTo(7.145, 17.3, 4.344, 16.268, 4.344, 11.67)
      ..cubicTo(4.344, 10.36, 4.809, 9.29, 5.579, 8.45)
      ..cubicTo(5.444, 8.147, 5.039, 6.927, 5.684, 5.274)
      ..cubicTo(5.684, 5.274, 6.689, 4.952, 8.984, 6.504)
      ..cubicTo(9.944, 6.237, 10.964, 6.105, 11.984, 6.098)
      ..cubicTo(13.004, 6.105, 14.024, 6.237, 14.984, 6.504)
      ..cubicTo(17.264, 4.952, 18.269, 5.274, 18.269, 5.274)
      ..cubicTo(18.914, 6.927, 18.509, 8.147, 18.389, 8.45)
      ..cubicTo(19.154, 9.29, 19.619, 10.36, 19.619, 11.67)
      ..cubicTo(19.619, 16.28, 16.814, 17.295, 14.144, 17.59)
      ..cubicTo(14.564, 17.95, 14.954, 18.686, 14.954, 19.81)
      ..cubicTo(14.954, 21.416, 14.939, 22.706, 14.939, 23.096)
      ..cubicTo(14.939, 23.411, 15.149, 23.786, 15.764, 23.666)
      ..cubicTo(20.565, 22.092, 24.0, 17.592, 24.0, 12.297)
      ..cubicTo(24.0, 5.67, 18.627, 0.297, 12.0, 0.297)
      ..close();

    canvas.drawPath(p, Paint()..color = Colors.white);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

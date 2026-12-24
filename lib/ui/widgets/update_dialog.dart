import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../application/app_scope.dart';
import '../../core/types/platform_results.dart';
import '../../core/types/update_types.dart';

Future<void> showUpdateDialog(
  BuildContext context, {
  required ReleaseInfo release,
  required LocalAppInfo localInfo,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _UpdateDialog(release: release, localInfo: localInfo),
  );
}

class _UpdateDialog extends StatefulWidget {
  final ReleaseInfo release;
  final LocalAppInfo localInfo;

  const _UpdateDialog({
    required this.release,
    required this.localInfo,
  });

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  bool _downloading = false;
  int _received = 0;
  int _total = 0;
  String? _downloadedPath;
  String? _statusNote;
  String? _error;

  String _fmtMb(int bytes) {
    if (bytes <= 0) return '0.0 MB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  Future<void> _startUpdate() async {
    if (kIsWeb) {
      setState(() {
        _error = '当前在网页预览模式，请在手机端直接安装，或到 GitHub Releases 页手动下载';
      });
      return;
    }

    // If already downloaded and waiting for unknown-sources permission, re-trigger install directly
    if (_downloadedPath != null) {
      await _triggerInstall(_downloadedPath!);
      return;
    }

    setState(() {
      _downloading = true;
      _error = null;
      _statusNote = '正在连接服务器下载安装包...';
      _received = 0;
      _total = widget.release.apkSizeBytes ?? 0;
    });

    try {
      final path = await AppScope.of(context).updates.downloadApk(
        widget.release,
        onProgress: (r, t) {
          if (!mounted) return;
          setState(() {
            _received = r;
            if (t > 0) _total = t;
            _statusNote =
                t > 0 ? '已下载 ${_fmtMb(r)} / ${_fmtMb(t)}' : '已下载 ${_fmtMb(r)}';
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _downloadedPath = path;
      });
      await _triggerInstall(path);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _downloading = false;
        _error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _triggerInstall(String path) async {
    final status = await AppScope.of(context).platform.installApk(path);
    if (!mounted) return;
    switch (status) {
      case ApkInstallStatus.started:
        setState(() {
          _statusNote = '已调起系统安装器，按提示完成覆盖升级即可';
          _error = null;
        });
        break;
      case ApkInstallStatus.needsPermission:
        setState(() {
          _statusNote = '请在系统页面允许「安装未知应用」，返回后点下方「立即安装」即可';
          _error = null;
        });
        break;
      case ApkInstallStatus.unsupported:
      case ApkInstallStatus.failed:
        setState(() {
          _error = '未能调起安装器，请稍后重试或到 GitHub Releases 页手动下载';
        });
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final progress = (_total > 0) ? (_received / _total).clamp(0.0, 1.0) : null;

    return AlertDialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      title: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              Icons.system_update_rounded,
              color: scheme.primary,
              size: 21,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '发现新版本 v${widget.release.version}',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  '当前 v${widget.localInfo.versionName} · ${widget.release.sizeLabel}',
                  style: TextStyle(
                    fontSize: 12,
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (widget.release.notes.isNotEmpty) ...[
              Text(
                '更新内容',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 8),
              ...widget.release.notes.map(
                (line) => Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '•  ',
                        style: TextStyle(
                          color: scheme.primary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Expanded(
                        child: Text(
                          line,
                          style: const TextStyle(fontSize: 13.5, height: 1.45),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (_downloading) ...[
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 7,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _statusNote ?? '正在下载...',
                style: TextStyle(
                  fontSize: 12,
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ] else if (_statusNote != null) ...[
              const SizedBox(height: 12),
              Text(
                _statusNote!,
                style: TextStyle(
                  fontSize: 12.5,
                  color: scheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(
                  fontSize: 12.5,
                  color: scheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (!_downloading)
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('稍后再说'),
          ),
        FilledButton.icon(
          onPressed: _downloading ? null : _startUpdate,
          icon: Icon(
            _downloadedPath != null
                ? Icons.install_mobile_rounded
                : Icons.download_rounded,
            size: 18,
          ),
          label: Text(
            _downloading
                ? '下载中...'
                : _downloadedPath != null
                    ? '立即安装'
                    : '应用内更新',
          ),
        ),
      ],
    );
  }
}

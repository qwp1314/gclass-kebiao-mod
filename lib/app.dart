import 'package:flutter/material.dart';
import 'application/app_controller.dart';
import 'application/app_scope.dart';
import 'core/contracts/app_services.dart';
import 'infrastructure/production_services.dart';
import 'ui/screens/home_shell.dart';
import 'ui/theme/app_theme.dart';

export 'application/app_controller.dart';

/// 应用组合根：只在这里决定生产环境使用哪套基础设施实现。
/// 页面与控制器只依赖 AppServices 中的 Port 接口。
class GdbtuKebiaoApp extends StatefulWidget {
  final AppServices? services;

  const GdbtuKebiaoApp({super.key, this.services});

  @override
  State<GdbtuKebiaoApp> createState() => _GdbtuKebiaoAppState();
}

class _GdbtuKebiaoAppState extends State<GdbtuKebiaoApp> {
  late final AppServices _services =
      widget.services ?? buildProductionServices();
  late final AppController _controller = AppController(
    config: _services.config,
    timetableStore: _services.timetableStore,
    widgets: _services.widgets,
    reminders: _services.reminders,
  );

  @override
  void initState() {
    super.initState();
    _controller.initialize();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      services: _services,
      child: MaterialApp(
        title: 'GClass',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: ThemeMode.system,
        home: HomeShell(controller: _controller),
      ),
    );
  }
}

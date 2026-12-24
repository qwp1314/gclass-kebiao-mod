import 'package:flutter/widgets.dart';
import '../core/contracts/app_services.dart';

/// 把统一模块入口挂到 Widget 树上，页面只通过契约访问系统能力。
class AppScope extends InheritedWidget {
  final AppServices services;

  const AppScope({
    super.key,
    required this.services,
    required super.child,
  });

  static AppServices of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope 未挂载：请确认页面位于 GdbtuKebiaoApp 之下');
    return scope!.services;
  }

  static AppServices? maybeOf(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<AppScope>()?.services;
  }

  @override
  bool updateShouldNotify(AppScope oldWidget) =>
      !identical(oldWidget.services, services);
}

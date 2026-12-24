# GClass 架构与模块接口

目标：依赖只朝内（UI → 应用层 → 契约/领域 → 模型），模块之间通过稳定 Port 交互；替换存储、平台通道、更新源或反馈通道时，页面和应用层不改代码。

## 分层

| 层 | 目录 | 允许依赖 | 职责 |
| --- | --- | --- | --- |
| 共享类型/契约 | `lib/core/` | 只依赖 `lib/models/` 与 `core/` 自身 | 定义跨模块数据结构和 Port 接口，不含 Flutter/IO/平台代码 |
| 领域 | `lib/domain/` | `models/`、`core/`、`domain/` 自身（纯 Dart） | 课表合并 `MergeService`、教务同步 `SyncPolicy`、考试颜色/合并 `ExamPolicy` |
| 应用 | `lib/application/` | `core/contracts`、`core/types`、`domain`、`models`、`flutter/foundation.dart` | `AppController` 编排用例与状态；`AppScope` 向 UI 暴露统一 Port 入口 |
| 展示 | `lib/ui/` | `application/`、`core/contracts`、`core/types`、`models`、`ui/` | 页面与组件；通过 `AppScope.of(context)` 取平台/更新/反馈 Port，不直接碰具体 Service |
| 基础设施 | `lib/services/`、`lib/infrastructure/`、`lib/infrastructure/audio/` | `core/contracts`、`core/types`、`models`、平台插件 | 各 Service 实现 Port；gateways 适配静态桥接；`production_services.dart` 组装生产实现 |
| 组合根 | `lib/app.dart` | 全部层（唯一允许装配 UI 与基础设施的地方） | 构造 `AppServices`、`AppController`，挂载 `AppScope` 与 `HomeShell` |

## 固定接口（Port）

所有能力入口集中在 `lib/core/contracts/app_services.dart` 的 `AppServices`：

- `ConfigPort`：启动配置、解析脚本、远端配置刷新（`ConfigService` 实现）
- `TimetableStorePort`：课表读取/保存/清空（`StorageService` 实现）
- `WidgetPort`：桌面小组件初始化与刷新（`WidgetService` 实现）
- `ReminderPort`：本地提醒、系统日历、测试提醒（`NotificationService` 实现）
- `PlatformPort`：版本信息、系统设置页、通知渠道、桌面组件快捷添加、APK 安装（`NativePlatformGateway` 实现）
- `UpdatePort`：版本检查与 APK 下载（`UpdateGateway` 实现）
- `FeedbackPort`：意见反馈提交与历史/回复（`FeedbackGateway` 实现）

模块输入输出统一使用 `lib/core/types/` 的结果类型（`LocalAppInfo`、`ReleaseInfo`、`FeedbackSubmitResult` 等）和 `lib/models/` 的领域模型（`SyncPayload` 已迁到 `lib/models/sync_payload.dart`）。

## 既有 import 兼容

以下旧路径保留为转发导出，外部无需立刻改 import：

- `lib/services/merge_service.dart` → `lib/domain/services/merge_service.dart`
- `lib/services/ratchet_sound.dart` → `lib/infrastructure/audio/ratchet_sound.dart`
- `lib/services/{config,storage,widget,notification,update,feedback}_service.dart`、`lib/services/native_bridge.dart` 继续 export 原有结果类型
- `lib/ui/screens/webview_sync_screen.dart` export `lib/models/sync_payload.dart`

## 改动规则

1. **UI 不 import `services/`、`infrastructure/` 或 `app.dart`**；系统能力用 `AppScope.of(context).platform / updates / feedback`，业务状态用传入的 `AppController`，或通过 `AppScope.of(context)` 取应用层入口。
2. **`AppController` 不 import Flutter 的 UI 库或具体 Service**，只通过构造函数注入的 Port 工作；新增业务副作用应先扩展 Port，再在基础设施实现。
3. **领域策略不依赖 Flutter**：颜色槽位数量用 `lib/core/constants/palette.dart` 的 `CourseColorSlots.count`，不要在 `domain/` 里 import `ui/theme/app_theme.dart`。
4. **换实现只动基础设施和组合根**：例如替换配置源、更新源或平台桥接，只改对应 Service/Gateway 与 `buildProductionServices()`；Port 方法签名不变时，UI、`AppController` 和测试无需修改。
5. **新增 Port 能力要同步**：契约文件、`AppServices`、生产组装、测试替身四处一起改；优先新增独立小接口/方法，避免把具体实现类型带进契约。
6. **守卫测试**：`test/architecture_test.dart` 静态检查分层 import；`test/architecture_ports_test.dart` 用假 Port 驱动 `AppController`，保证可替换性。改架构后运行 `flutter analyze` 与 `flutter test`。

## 依赖方向

```
lib/ui ──> lib/application ──> lib/core/contracts ──> lib/models
   │              │                    ▲
   │              └──> lib/domain ─────┘ (core/constants, models)
   │
   └──> AppScope (core/contracts ports)
lib/app.dart (组合根) ──> lib/infrastructure/production_services ──> lib/services + gateways ──> 平台插件
```

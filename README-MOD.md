# GClass 课刻 · 液体玻璃组件二改版

以 [ArousX/gdbtu-kebiao](https://github.com/ArousX/gdbtu-kebiao) 的 **v1.0.2（1.0.2+3）** 为基线做的非官方二改，**只重做 Android 桌面小组件层**，App 本体（课表同步、教务登录、提醒、UI）完全保持上游原样。

> 本项目按上游 **GPL-3.0** 协议分发，保留原作者署名与 LICENSE；衍生分发请同样开源。

## 改了什么

| 项目 | 上游 1.0.2 | 本项目 |
| --- | --- | --- |
| 组件外观 | 浅色简洁卡（固定浅色） | 液体玻璃：26dp 圆角、多层内高光、双描边；浅色淡天蓝玻璃 / 深色暗玻璃 |
| 深浅色 | 无 | 跟随系统自动切换（`values-night` + 运行时选底图） |
| 2×2 小卡 | 静态徽标+课名+教室+时段（App 不打开就不更新） | 每分钟实时选课（正在上优先，否则最近一节），红色倒计时自动缩字号（14 → 12.5 → 11.5sp） |
| 4×2 大卡 | 3 行静态文本 | 可滑动列表（ListView + RemoteViewsService），每行左侧色条、行内 `教室 · 距上课 1 小时 48 分钟` |
| 倒计时 | 无 | `距上课 12 分钟` / `距上课 1 小时 48 分钟` / `上课中 · 剩 20 分钟` / `已下课` |
| 刷新机制 | 两个组件各自排闹钟（易差 1 分钟） | 单一节拍器 `WidgetTick`：整分钟 +400ms 唤醒一次，同时刷新两张卡 |
| 添加组件 | 只能进系统组件选择器找 | 长按图标 → 「添加组件」→ 系统 `requestPinAppWidget` 授权框，小卡确认后自动接着加大卡 |

数据来源仍是上游 Dart 写入的 `HomeWidgetPreferences`（`widget_header` / `widget_list_json` / `widget_next_*`），组件只读不改，所以 App 与组件不会打架。

## 目录

```
glass-widgets/
  android/src/com/gclass/wpatch/     # 组件渲染 / 节拍器 / 一键添加（Java，R 无关，靠 getIdentifier 找资源）
  android/res/layout/                # 玻璃版布局（widget_next_class / widget_today_list / widget_row_item）
  android/res/drawable/              # 玻璃底图：widget_bg_hero_* / widget_bg_card_* / widget_row_card 等
  android/res/values,values-night/   # gc_w_* 深浅两套文字色
  android/res/xml/shortcuts.xml      # 长按图标的「添加组件」入口
  android/AndroidManifest.entries.xml # 需要并入清单的条目（已注明替换哪两处）
tools/build-patched-apk.sh           # 把补丁打进官方 APK 的可复现脚本
```

## 构建

**方式 A：补丁官方 APK（本仓库采用并已实测）**

```bash
./tools/build-patched-apk.sh GClass-课刻-v1.0.2.apk ./your.keystore youralias yourpass
```

脚本做的事：`apktool d -s` 解包 → 覆盖 `res/` 玻璃资源 → 改清单（两个组件 receiver 换成 `com.gclass.wpatch.*`，新增服务/节拍器/一键添加）→ `javac + d8` 编出 `classes3.dex` → `apktool b` → `zipalign` → `apksigner`。

> 关键点：资源表里既有的 2972 个资源 ID 保持原值（只新增），所以官方 dex 里的 `R` 引用不会错位。

**方式 B：并入上游源码重编（现在的做法，推荐）**

```bash
flutter create --org fun.arousx --project-name gdbtu_kebiao --platforms android .
node scripts/prepare_native.mjs
python3 tools/integrate_glass_widgets.py   # 复制 Java 补丁类与玻璃资源、改清单、改 MainActivity、写 R8 保留规则
flutter pub get && flutter build apk --release
```

`integrate_glass_widgets.py` 会顺手把 `android.app.shortcuts` 挂到首页 Activity，并在清单里加 `io.flutter.embedding.android.EnableImpeller=false`：Flutter 3.27 起 Impeller 默认开启，个别机型一到启动就闪退，关掉即可正常进 App。

**当前版本（本仓库 HEAD）** 还包含两处 App 内改动：

- 设置页删除「关于制作者 · ArousX」整个条目（`lib/ui/screens/settings_screen.dart`，`creator_screen.dart` 文件保留）
- 大旺校区作息改为 10 节，删除原第 11 节（21:10–21:55）：`assets/config/config.json` 的 `campusSchedules.dawang.bellSchedule` 与 `lib/models/app_config.dart` 的 `defaultDawangBellSchedule` 同步改动；星湖校区仍 11 节

## 安装注意

- 与官方包签名不同，**安装前需先卸载官方版本**，App 数据会清空，装好后重新登录教务同步一次课表。
- 桌面长按图标出现「添加组件」；个别启动器不支持 pin 快捷方式时，会提示改用长按桌面手动添加。
- 组件每分钟自对齐；若刚装上还停在旧数字，等一拍即可。

## 免责

非官方改版，与作者 ArousX 无关；上游若更新（1.0.3+）需重新打补丁。仅个人学习与自用。

## 应用内更新（对接自己的 GitHub Releases）

- 检查更新地址：`https://api.github.com/repos/qwp1314/gclass-kebiao-mod/releases/latest`（仓库需为 public，否则匿名请求 404）
- 版本号规则：Release 的 tag 形如 `v1.0.3+5`，`+` 后即 versionCode；App 用 versionCode 优先、再比 semver 判断是否为新版
- 更新内容：取 Release 正文（`RELEASE_NOTES.md`），每条一行，自动去掉 `-`、`**` 等 Markdown 符号
- 安装包：取 Release 里第一个 `.apk` 资产，直接走 `browser_download_url` 下载，大小显示用资产的 `size`
- 发新版：改 `RELEASE_NOTES.md` → 跑 `tools/release.sh 1.0.3+5`，CI 会解码 `KEYSTORE_BASE64` 用同一套签名（`b40c6df5…`）打 release 包并自动建 Release，保证能覆盖安装

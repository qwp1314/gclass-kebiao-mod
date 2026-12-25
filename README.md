<div align="center">
  <img src="assets/icon/app_icon.png" alt="GClass 课刻" width="96" height="96" />
  <h1>GClass 课刻</h1>
  <p><strong>广东工商职业技术大学（GDBTU）课表与考试安排 App</strong></p>
  <p>一次登录教务，之后本地离线秒开；支持液体玻璃桌面小组件、考试安排、系统日历与课前提醒</p>
  <p>
    <a href="https://github.com/qwp1314/gclass-kebiao-mod/releases/latest"><img src="https://img.shields.io/github/v/release/qwp1314/gclass-kebiao-mod?label=release" alt="Latest Release" /></a>
    <a href="LICENSE"><img src="https://img.shields.io/badge/License-GPL--3.0-blue.svg" alt="License: GPL-3.0" /></a>
    <img src="https://img.shields.io/badge/Flutter-3.27-02569B?logo=flutter&logoColor=white" alt="Flutter 3.27" />
    <img src="https://img.shields.io/badge/Android-7.0%2B-3DDC84?logo=android&logoColor=white" alt="Android 7.0+" />
  </p>
</div>

---

**GClass 课刻** 是面向广东工商职业技术大学学生的非官方课表工具：登录学校教务系统同步一次，就能在本机离线查看单日 / 整周课表、考试安排、教学周与校区作息，并把课程与考试提醒托管到桌面小组件、系统日历或本地通知。

> 本项目是基于 [ArousX/gdbtu-kebiao](https://github.com/ArousX/gdbtu-kebiao) 演进的个人二改版，按 **GPL-3.0** 协议开源；与广东工商职业技术大学官方及原作者无隶属或合作关系。当前正式版为 **v2.3.5（211）**。

## 功能亮点

- **一次登录，自动同步教务**
  内置 WebView 走学校 WebVPN + CAS 登录，自动解析整学期课表、网络课、教学周与校历；支持教务同源列表接口（GBK）解析，并在列表异常时回退到个人课表二维表与课表直连页读取。
- **学期、周数与作息自动读取**
  同步时读取当前学期、当前教学周、总周数与第 1 周周一日期；自动识别星湖 / 大旺校区作息（星湖 11 节、大旺 10 节），也可按校区逐节自定义。
- **考试安排模块**
  从教务「课程考试 → 考试安排表」读取多学期、多轮次考试，考试日期严格按原文年月日读取；支持同源 fetch 兜底、待考 / 已结束 / 全部筛选、倒计时、手动添加与编辑、选色、删除。任一学期或轮次读取失败时不会用不完整数据覆盖已有考试；已编辑 / 已删除的考试在重同步时按用户版本保留。
- **DawnUI 风格滚轮选择**：选周、时间与课程 / 考试编辑字段统一为滚轮选择；开始节到结束节、考试开始时间到结束时间采用叠卡切换，滚轮切换带轻微震动；叠卡往返保持滚轮位置，惯性滚动时确认自动对齐当前项，窄屏等比缩放不溢出。
- **今日与周课表**
  启动即看今日课程与下一节倒计时，当日课程结束后自动预告明日；周课表支持左右滑切周、玻璃滚轮选周、保留垂直滚动位置、长按拖拽调课（只改当周，不污染其他周）、冲突高亮与周末自动展开。
- **液体玻璃桌面小组件**
  提供 4×2「今日 / 明日课表」大卡与 2×2「下一节课」小卡：液态玻璃深浅色外观、整分钟自刷新、大卡今日 / 明日两页同步平移切换、静止帧不重播动画；已移除陀螺仪倾斜，避免误触发与耗电。
- **提醒与系统日历**
  支持写入「GClass」专属系统日历、本地课前通知、精确闹钟与电池白名单体检；课前提醒可选 10 / 15 / 20 / 30 分钟，含上课与考试提醒，并提供一键测试。
- **手动编辑与无损重同步**
  支持手动加课、蹭课、隐藏 / 免听、临时调课与颜色调整；重新同步课表时保留手动课程与用户编辑，遇到时段冲突会给出提示。
- **应用内更新**
  直接读取本仓库 GitHub Releases 检查新版本并下载安装包，支持多通道加速；解析器始终使用 APK 内置版本，避免远程旧脚本覆盖本地修复。

## 隐私说明

- 教务登录在学校官方 WebVPN / CAS 页面内完成，**学号、密码、Cookie、课表与考试数据均保存在手机本地**，不会上传到第三方服务器。
- 仅在用户主动提交「意见反馈与 Bug 上报」时，将反馈内容发送到本项目的 GitHub Issues；不会附带教务账号、密码或课表数据。
- 解析脚本随 APK 内置发布，不依赖下载远程脚本；完整源码公开可审计。

## 下载与安装

- **正式版下载**：前往 [GitHub Releases](https://github.com/qwp1314/gclass-kebiao-mod/releases/latest) 下载最新 APK；App 设置页也支持直接检查更新并覆盖安装。
- **系统要求**：Android 7.0（API 21）及以上。
- **签名说明**：本项目各正式版使用同一签名，后续可直接覆盖升级；若手机曾安装上游官方版本，因签名不同需先卸载一次（会清空本地数据），再重新登录教务同步。
- **iOS 说明**：仓库保留 WidgetKit 参考代码，目前仅自动构建 Android APK，未提供 iOS 签名安装包。

## 版本号规则

- 正式版采用 `v主版本.次版本.修订号`，Android `versionCode` 单调递增，例如 `v2.3.2+198`。
- 测试版在对应正式版版本号后追加数字并逐次递增：`v2.3.2.1`、`v2.3.2.2`……
- 推送 `v*` 格式的 tag 会触发 GitHub Actions 自动测试、构建 Android APK 并创建 GitHub Release。

## 项目结构

```text
.
├── assets/
│   ├── config/
│   │   ├── config.json          # 学校入口、校历、星湖 / 大旺作息与默认配置
│   │   └── parser.js            # 青果教务课表 / 考试 / 元数据解析脚本
│   └── icon/                    # 应用图标
├── lib/
│   ├── app.dart                 # 全局状态与路由入口
│   ├── models/                  # 课程、课表、考试、校区 / 作息模型
│   ├── services/                # 存储、配置、合并、更新、提醒、桌面组件与反馈服务
│   └── ui/
│       ├── screens/             # 单日、周课表、考试安排、教务同步、引导与设置
│       ├── theme/               # 液态玻璃视觉与动效
│       └── widgets/             # 课程 / 考试编辑、作息编辑、选周与通用组件
├── glass-widgets/               # 原生液体玻璃桌面组件（Java / RemoteViews / 资源）
├── native/                      # Android 原生提醒 / 日历 / 旧组件与 iOS 参考模板
├── scripts/prepare_native.mjs   # 注入原生平台配置
├── tools/
│   ├── integrate_glass_widgets.py # 合并玻璃组件到 Android 工程
│   ├── patch_android_signing.py   # CI 注入正式签名
│   └── release.sh                 # 发布辅助脚本
├── test/                        # 解析器、课表逻辑、考试与周表拖拽测试
├── RELEASE_NOTES.md             # 当前版本更新说明（Release 正文）
└── .github/workflows/build.yml  # 测试、构建与本仓库 Release 发布流水线
```

## 本地开发与构建

**环境要求**：Flutter 3.27.4（Dart `>=3.5.0 <4.0.0`）、Node.js 20、JDK 17、Android SDK。

```bash
# 1. 生成 Android 平台壳
flutter create --org com.arousx --project-name gdbtu_kebiao --platforms android .

# 2. 注入原生能力并合入液体玻璃桌面组件
node scripts/prepare_native.mjs
python3 tools/integrate_glass_widgets.py

# 3. 安装依赖并运行测试
flutter pub get
node test/parser_test.mjs
flutter analyze
flutter test

# 4. 构建 Android Release APK
flutter build apk --release
```

正式版签名由 CI 通过仓库 Secrets（`KEYSTORE_BASE64`、`GCSTORE_PASS`、`GKEY_ALIAS`、`GKEY_PASS`）注入；本地自编译请使用自己的 keystore，仓库内不包含任何签名私钥。

## 开源协议与免责声明

- 本项目基于 **GNU General Public License v3.0（GPL-3.0）** 开源，详见 [LICENSE](LICENSE)。二次分发或修改后分发须保留原作者署名并以同等协议公开完整修改源码。
- 本项目为学生个人业余开发的非官方工具，与广东工商职业技术大学官方及教务处无关。
- 课表、考试与作息数据来自学校教务系统页面解析，如遇教务临时调整或系统改版，请以学校官方通知为准；软件按「现状（AS IS）」提供，详见 LICENSE。
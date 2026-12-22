#!/usr/bin/env python3
"""把 glass-widgets 原生组件层并入 `flutter create` 生成的 android/ 平台壳。

在 `flutter create --org com.arousx --project-name gdbtu_kebiao --platforms android .`
与 `node scripts/prepare_native.mjs` 之后执行：

    python3 tools/integrate_glass_widgets.py

做的事：
  1. 复制 12 个 Java 补丁类到 android/app/src/main/java/com/gclass/wpatch/
  2. 复制玻璃布局 / 底图 / 颜色 / 文案 / 快捷方式资源
  3. 清单：把 Application 换成 com.gclass.wpatch.WidgetApplication，
     把官方两个组件 receiver 换成 com.gclass.wpatch.SmallProvider / BigProvider，
     追加 RowService / TickReceiver / ModeReceiver / PinReceiver / PinActivity，
     MainActivity 挂 android.app.shortcuts，并关闭 Impeller（部分机型上启动闪退的兜底）
  4. MainActivity 的一键添加改用新 provider 类，删除旧的 Kotlin provider（其布局已被玻璃版覆盖）
  5. proguard 保留补丁类（R8 会按名单裁剪）
"""
import pathlib
import shutil
import sys

def replace_or_fail(text: str, old: str, new: str, label: str) -> str:
    """关键替换：锚点对不上直接报错退出，绝不静默产出 receiver 类不存在的包。
    已替换过（重跑脚本）时 new 已存在，放行。"""
    if old in text:
        return text.replace(old, new)
    if new in text:
        return text
    print(f"集成锚点对不上：{label}，找不到 {old!r}", file=sys.stderr)
    raise SystemExit(1)


ROOT = pathlib.Path(__file__).resolve().parent.parent
APPM = ROOT / "android" / "app" / "src" / "main"
PATCH = ROOT / "glass-widgets" / "android"

PROVIDER_ENTRIES = """
        <service android:exported="false" android:name="com.gclass.wpatch.RowService" android:permission="android.permission.BIND_REMOTEVIEWS"/>
        <receiver android:exported="false" android:name="com.gclass.wpatch.TickReceiver">
            <intent-filter>
                <action android:name="com.arousx.gdbtu_kebiao.WIDGET_TICK"/>
                <action android:name="com.arousx.gdbtu_kebiao.WIDGET_CATCHUP"/>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.TIME_SET"/>
                <action android:name="android.intent.action.TIMEZONE_CHANGED"/>
            </intent-filter>
        </receiver>
        <receiver android:exported="false" android:name="com.gclass.wpatch.ModeReceiver">
            <intent-filter>
                <action android:name="com.arousx.gdbtu_kebiao.TOGGLE_LIST_MODE"/>
            </intent-filter>
        </receiver>
        <receiver android:exported="false" android:name="com.gclass.wpatch.PinReceiver">
            <intent-filter>
                <action android:name="com.arousx.gdbtu_kebiao.PIN_NEXT"/>
            </intent-filter>
        </receiver>
        <activity android:excludeFromRecents="true" android:exported="true" android:name="com.gclass.wpatch.PinActivity" android:noHistory="true" android:theme="@android:style/Theme.Translucent.NoTitleBar"/>
"""


def main() -> int:
    if not (APPM / "AndroidManifest.xml").exists():
        print("先跑 flutter create 生成 android/ 平台壳", file=sys.stderr)
        return 1

    # 1. Java 补丁类
    dst_src = APPM / "java" / "com" / "gclass" / "wpatch"
    dst_src.mkdir(parents=True, exist_ok=True)
    for java in (PATCH / "src" / "com" / "gclass" / "wpatch").glob("*.java"):
        shutil.copy2(java, dst_src / java.name)

    # 2. 资源
    res = APPM / "res"
    for sub, target in (
        ("layout", res / "layout"),
        ("drawable", res / "drawable"),
        ("drawable-night", res / "drawable-night"),
        ("drawable-xxhdpi", res / "drawable-xxhdpi"),
        ("drawable-night-xxhdpi", res / "drawable-night-xxhdpi"),
        ("anim", res / "anim"),
        ("interpolator", res / "interpolator"),
        ("values", res / "values"),
        ("values-night", res / "values-night"),
        ("xml", res / "xml"),
    ):
        target.mkdir(parents=True, exist_ok=True)
        src = PATCH / "res" / sub
        if src.exists():
            for f in sorted(src.iterdir()):
                # 跳过备份文件（如 .bak_today.xml）：资源名以点开头，
                # 拷进包 AAPT 可能报错；flat 布局等未引用资源保留不动。
                if f.name.startswith(".bak"):
                    continue
                if f.is_file() and f.suffix in (".xml", ".png"):
                    shutil.copy2(f, target / f.name)

    # 2.1 squircle 背景改成了 xxhdpi 的 9-patch，
    #     要把早先集成进 app 的同名 xml 副本删掉，否则同资源两份不同限定符会打架
    replaced = set()
    for dens in ("drawable-xxhdpi", "drawable-night-xxhdpi"):
        d = PATCH / "res" / dens
        if d.exists():
            for f in d.iterdir():
                if f.name.endswith(".9.png"):
                    replaced.add(f.name[:-len(".9.png")])
    for out_sub in ("drawable", "drawable-night", "drawable-xxhdpi", "drawable-night-xxhdpi"):
        d = res / out_sub
        if not d.exists():
            continue
        for f in d.iterdir():
            stem = f.name
            for suffix in (".9.png", ".xml", ".png"):
                if stem.endswith(suffix):
                    stem = stem[: -len(suffix)]
                    break
            if stem in replaced and not (PATCH / "res" / out_sub / f.name).exists():
                f.unlink()
                print("removed stale", f.name, "from", out_sub)

    # 3. 清单
    man = APPM / "AndroidManifest.xml"
    s = man.read_text()
    # 捕获系统的 uiMode 变化，深浅色自动切换后立即重建组件，不用等用户点按钮
    s = replace_or_fail(s, 'android:name="${applicationName}"',
                        'android:name="com.gclass.wpatch.WidgetApplication"',
                        "application class")
    s = replace_or_fail(s, 'android:name=".NextClassWidgetProvider"',
                        'android:name="com.gclass.wpatch.SmallProvider"',
                        "NextClassWidgetProvider receiver")
    s = replace_or_fail(s, 'android:name=".TodayListWidgetProvider"',
                        'android:name="com.gclass.wpatch.BigProvider"',
                        "TodayListWidgetProvider receiver")
    anchor = '<meta-data\n            android:name="flutterEmbedding"'
    meta = ('<meta-data android:name="android.app.shortcuts" android:resource="@xml/shortcuts" />\n'
            '        <meta-data android:name="io.flutter.embedding.android.EnableImpeller" android:value="false" />\n        ')
    if "android.app.shortcuts" not in s:
        i = s.find(anchor)
        if i < 0:
            print("找不到 flutterEmbedding meta-data 锚点", file=sys.stderr)
            return 1
        s = s[:i] + meta + s[i:]
    # 重跑旧清单时补齐后加的 TickReceiver action（补刷/改时间），
    # 否则升级集成后这些广播永远到不了接收器
    for act in ("com.arousx.gdbtu_kebiao.WIDGET_CATCHUP",
                "android.intent.action.TIME_SET",
                "android.intent.action.TIMEZONE_CHANGED"):
        if act not in s and "com.arousx.gdbtu_kebiao.WIDGET_TICK" in s:
            s = s.replace(
                '<action android:name="com.arousx.gdbtu_kebiao.WIDGET_TICK"/>',
                '<action android:name="com.arousx.gdbtu_kebiao.WIDGET_TICK"/>\n'
                f'                <action android:name="{act}"/>', 1)
    if "com.gclass.wpatch.RowService" not in s:
        idx = s.rfind("</application>")
        if idx < 0:
            print("找不到 </application>", file=sys.stderr)
            return 1
        line_start = s.rfind("\n", 0, idx) + 1
        indent = s[line_start:idx]
        s = s[:line_start] + "".join(indent + ln.strip() + "\n" if ln.strip() else "\n" for ln in PROVIDER_ENTRIES.strip("\n").splitlines()) + s[line_start:]
    man.write_text(s)

    # 4. MainActivity 改指向新组件类，删除旧 Kotlin provider
    kt = APPM / "kotlin" / "com" / "arousx" / "gdbtu_kebiao"
    activity = kt / "MainActivity.kt"
    if activity.exists():
        t = activity.read_text()
        t = replace_or_fail(t, "NextClassWidgetProvider::class.java",
                            "com.gclass.wpatch.SmallProvider::class.java",
                            "MainActivity NextClassWidgetProvider")
        t = replace_or_fail(t, "TodayListWidgetProvider::class.java",
                            "com.gclass.wpatch.BigProvider::class.java",
                            "MainActivity TodayListWidgetProvider")
        activity.write_text(t)
    for name in ("NextClassWidgetProvider.kt", "TodayListWidgetProvider.kt"):
        p = kt / name
        if p.exists():
            p.unlink()

    # 5. R8 保留名单
    pro = ROOT / "android" / "app" / "proguard-rules.pro"
    text = pro.read_text() if pro.exists() else ""
    if "com.gclass.wpatch" not in text:
        pro.write_text(text + "\n-keep class com.gclass.wpatch.** { *; }\n")

    print("glass-widgets 已并入 android/")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

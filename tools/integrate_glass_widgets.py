#!/usr/bin/env python3
"""把 glass-widgets 原生组件层并入 `flutter create` 生成的 android/ 平台壳。

在 `flutter create --org fun.arousx --project-name gdbtu_kebiao --platforms android .`
与 `node scripts/prepare_native.mjs` 之后执行：

    python3 tools/integrate_glass_widgets.py

做的事：
  1. 复制 11 个 Java 补丁类到 android/app/src/main/java/com/gclass/wpatch/
  2. 复制玻璃布局 / 底图 / 颜色 / 文案 / 快捷方式资源
  3. 清单：把官方两个组件 receiver 换成 com.gclass.wpatch.SmallProvider / BigProvider，
     追加 RowService / TickReceiver / ModeReceiver / PinReceiver / PinActivity，
     MainActivity 挂 android.app.shortcuts，并关闭 Impeller（部分机型上启动闪退的兜底）
  4. MainActivity 的一键添加改用新 provider 类，删除旧的 Kotlin provider（其布局已被玻璃版覆盖）
  5. proguard 保留补丁类（R8 会按名单裁剪）
"""
import pathlib
import shutil
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
APPM = ROOT / "android" / "app" / "src" / "main"
PATCH = ROOT / "glass-widgets" / "android"

PROVIDER_ENTRIES = """
        <service android:exported="false" android:name="com.gclass.wpatch.RowService" android:permission="android.permission.BIND_REMOTEVIEWS"/>
        <receiver android:exported="false" android:name="com.gclass.wpatch.TickReceiver">
            <intent-filter>
                <action android:name="com.arousx.gdbtu_kebiao.WIDGET_TICK"/>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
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
        ("anim", res / "anim"),
        ("interpolator", res / "interpolator"),
        ("values", res / "values"),
        ("values-night", res / "values-night"),
        ("xml", res / "xml"),
    ):
        target.mkdir(parents=True, exist_ok=True)
        for f in (PATCH / "res" / sub).glob("*.xml"):
            shutil.copy2(f, target / f.name)

    # 3. 清单
    man = APPM / "AndroidManifest.xml"
    s = man.read_text()
    s = s.replace('android:name=".NextClassWidgetProvider"',
                  'android:name="com.gclass.wpatch.SmallProvider"')
    s = s.replace('android:name=".TodayListWidgetProvider"',
                  'android:name="com.gclass.wpatch.BigProvider"')
    anchor = '<meta-data\n            android:name="flutterEmbedding"'
    meta = ('<meta-data android:name="android.app.shortcuts" android:resource="@xml/shortcuts" />\n'
            '        <meta-data android:name="io.flutter.embedding.android.EnableImpeller" android:value="false" />\n        ')
    if "android.app.shortcuts" not in s:
        i = s.find(anchor)
        if i < 0:
            print("找不到 flutterEmbedding meta-data 锚点", file=sys.stderr)
            return 1
        s = s[:i] + meta + s[i:]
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
        t = t.replace("NextClassWidgetProvider::class.java", "com.gclass.wpatch.SmallProvider::class.java")
        t = t.replace("TodayListWidgetProvider::class.java", "com.gclass.wpatch.BigProvider::class.java")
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

#!/usr/bin/env bash
# 把 glass-widgets 原生组件层打进官方 APK，产出可安装的签名包。
#
# 用法：
#   ./tools/build-patched-apk.sh <官方APK> <签名keystore> <alias> <storepass>
# 例：
#   ./tools/build-patched-apk.sh ~/GClass-课刻-v1.0.2.apk ~/gclass.keystore gclass gclass2026
#
# 依赖：JDK17、Android build-tools（aapt2/zipalign/apksigner/d8）、apktool.jar
set -euo pipefail

APK=${1:?官方 APK 路径}
KS=${2:?签名 keystore 路径}
ALIAS=${3:-gclass}
PASS=${4:-changeit}

ROOT=$(cd "$(dirname "$0")/.." && pwd)
PATCH="$ROOT/glass-widgets"
WORK=${WORK:-/tmp/gclass-build}
APKTOOL=${APKTOOL:-/tmp/apktool.jar}
BUILD_TOOLS=${BUILD_TOOLS:-$(dirname "$(command -v aapt2 || echo /tmp/sdk/android-sdk/build-tools/34.0.0/aapt2)")}
ANDROID_JAR=${ANDROID_JAR:-/tmp/sdk/android-sdk/platforms/android-35/android.jar}

mkdir -p "$WORK"
rm -rf "$WORK/dec"
java -jar "$APKTOOL" d -f -s "$APK" -o "$WORK/dec"

# 1) 资源覆盖：布局 / 玻璃底图 / 颜色 / 快捷方式 / 文案
cp "$PATCH/android/res/layout/"*.xml "$WORK/dec/res/layout/"
cp "$PATCH/android/res/drawable/"*.xml "$WORK/dec/res/drawable/"
cp "$PATCH/android/res/values/colors_widget.xml" "$WORK/dec/res/values/"
mkdir -p "$WORK/dec/res/values-night"
cp "$PATCH/android/res/values-night/colors_widget.xml" "$WORK/dec/res/values-night/"
cp "$PATCH/android/res/values/strings_patch.xml" "$WORK/dec/res/values/"
cp "$PATCH/android/res/xml/shortcuts.xml" "$WORK/dec/res/xml/"

# 2) 清单改造
python3 - "$WORK/dec/AndroidManifest.xml" "$PATCH/android/AndroidManifest.entries.xml" <<'PY'
import re, sys
man, entries = sys.argv[1], sys.argv[2]
s = open(man).read()
body = open(entries).read()
# 去掉注释块，只留元素
body = re.sub(r'<!--.*?-->', '', body, flags=re.S).strip()
s = s.replace('android:name="com.arousx.gdbtu_kebiao.NextClassWidgetProvider"',
              'android:name="com.gclass.wpatch.SmallProvider"')
s = s.replace('android:name="com.arousx.gdbtu_kebiao.TodayListWidgetProvider"',
              'android:name="com.gclass.wpatch.BigProvider"')
# 主页 Activity 挂 shortcut
s = s.replace('<meta-data android:name="io.flutter.embedding.android.NormalTheme"',
              '<meta-data android:name="android.app.shortcuts" android:resource="@xml/shortcuts"/>\n            <meta-data android:name="io.flutter.embedding.android.NormalTheme"')
# 其余新增条目插到首个 flutterlocalnotifications receiver 之前
anchor = '<receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver"/>'
s = s.replace(anchor, body + '\n        ' + anchor)
open(man, 'w').write(s)
PY

# 3) 编译补丁类 → classes3.dex
rm -rf "$WORK/out" "$WORK/dex"
mkdir -p "$WORK/out" "$WORK/dex"
javac -source 8 -target 8 -bootclasspath "$ANDROID_JAR" -d "$WORK/out" "$PATCH/android/src/com/gclass/wpatch/"*.java
d8 --min-api 21 --lib "$ANDROID_JAR" --output "$WORK/dex" "$WORK"/out/com/gclass/wpatch/*.class
cp "$WORK/dex/classes.dex" "$WORK/dec/classes3.dex"

# 4) 重打包 + 对齐 + 签名
java -jar "$APKTOOL" b "$WORK/dec" -o "$WORK/patched.apk"
"$BUILD_TOOLS/zipalign" -f -p 4 "$WORK/patched.apk" "$WORK/aligned.apk"
"$BUILD_TOOLS/apksigner" sign --ks "$KS" --ks-pass "pass:$PASS" --key-pass "pass:$PASS" \
    --ks-key-alias "$ALIAS" --out "$ROOT/dist/GClass-glass-widgets.apk" "$WORK/aligned.apk"

echo "完成：$ROOT/dist/GClass-glass-widgets.apk"
echo "注意：与官方包签名不同，安装前需先卸载官方版本（App 数据会清空）。"

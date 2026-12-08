#!/usr/bin/env python3
"""把 flutter create 生成的 android/app/build.gradle 改成从环境变量读取签名配置。

CI 里 android/ 目录是每次 build 前用 `flutter create` 现生成的，所以签名必须在这里补，
否则产出的是 debug 签名包，装不进已装过正式签名版本的手机。
"""
import pathlib
import re

path = pathlib.Path("android/app/build.gradle")
s = path.read_text(encoding="utf-8")

if "GCSTORE" in s:
    print("signing already patched, skip")
    raise SystemExit(0)

# 1) release 构建用的签名从 debug 换成 release
s = re.sub(
    r"signingConfig\s*=\s*signingConfigs\.debug",
    "signingConfig = signingConfigs.release",
    s,
)

# 2) 追加 release 签名配置（读 env，缺 key 时为空配置）
s = s.rstrip("\n") + """

android.signingConfigs {
    release {
        def ksPath = System.getenv("GCSTORE")
        if (ksPath != null && file(ksPath).exists()) {
            storeFile file(ksPath)
            storePassword System.getenv("GCSTORE_PASS")
            keyAlias System.getenv("GKEY_ALIAS")
            keyPassword System.getenv("GKEY_PASS")
        }
    }
}
"""

path.write_text(s, encoding="utf-8")
print("patched android/app/build.gradle signing config")

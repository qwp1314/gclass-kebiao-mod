#!/usr/bin/env python3
"""把 flutter create 生成的 android/app/build.gradle 改成从环境变量读取签名配置。

CI 里 android/ 目录可能由 `flutter create` 现生成，所以签名必须在这里补，
否则产出的是 debug 签名包，装不进已装过正式签名版本的手机。

要点：
- 先算好 keystore 路径与是否存在，再进 signingConfigs，避免在 SigningConfig 闭包里调用 file()
- 插到 android {} 开头，保证早于 buildTypes 里的 signingConfigs.release 引用
"""
import pathlib
import re

path = pathlib.Path("android/app/build.gradle")
s = path.read_text(encoding="utf-8")

if "GCSTORE" in s or "gclassKsPath" in s:
    print("signing already patched, skip")
    raise SystemExit(0)

# 1) release 构建用的签名从 debug 换成 release
s = re.sub(
    r"signingConfig\s*=\s*signingConfigs\.debug",
    "signingConfig = signingConfigs.release",
    s,
)

# 2) 在 android {} 块开头插入 release 签名配置（必须早于 buildTypes 引用）
block = """    def gclassKsPath = System.getenv("GCSTORE")
    def gclassKsFile = gclassKsPath != null ? file(gclassKsPath) : null
    def gclassHasKs = gclassKsFile != null && gclassKsFile.exists()

    signingConfigs {
        release {
            if (gclassHasKs) {
                storeFile gclassKsFile
                storePassword System.getenv("GCSTORE_PASS")
                keyAlias System.getenv("GKEY_ALIAS")
                keyPassword System.getenv("GKEY_PASS")
            }
        }
    }

"""
m = re.search(r"android\s*\{\n", s)
assert m, "android block not found"
s = s[: m.end()] + block + s[m.end():]

path.write_text(s, encoding="utf-8")
print("patched android/app/build.gradle signing config")

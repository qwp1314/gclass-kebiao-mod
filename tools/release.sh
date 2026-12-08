#!/usr/bin/env bash
# 用法：tools/release.sh 1.0.3+5
# 作用：改 pubspec 版本 → 提交 → 打 v1.0.3+5 tag → 推送，CI 自动签名并发布 Release
set -e
VER="${1:?用法: tools/release.sh 1.0.3+5}"
cd "$(dirname "$0")/.."
sed -i "s/^version: .*/version: $VER/" pubspec.yaml
git add pubspec.yaml RELEASE_NOTES.md
git commit -m "release: v$VER"
git tag -f "v$VER"
git push origin HEAD
git push -f origin "refs/tags/v$VER"
echo "已推送 v$VER，约 10 分钟后到 $1 的 Releases 页查看"

#!/usr/bin/env bash
# release.sh — 构建并打标签，供 App 检查更新获取新版本
#
# 流程：build-release.sh 构建 APK → 生成 release notes → 打 tag →
#       输出 APK 与说明，供手动/自动化上传到 GitHub Release。
#
# 用法：
#   ./publish-release.sh                       # 使用 config.prop 中的版本
#   TAG=v0972f67d-alpha-hw ./publish-release.sh  # 指定 tag
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

say()  { printf '\033[1;32m[*]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*"; exit 1; }

APK_ARM64="Magisk-Alpha-0972f67d-alpha-hw-arm64.apk"
APK_ARM32="Magisk-Alpha-0972f67d-alpha-hw-arm32.apk"
VERSION_NAME="$(grep -E '^version=' config.prop | head -1 | cut -d= -f2)"
VERSION_CODE="$(grep -E '^versionCode=' app/gradle.properties | head -1 | cut -d= -f2)"
[ -n "$VERSION_NAME" ] || die "无法从 config.prop 读取 version"
[ -n "$VERSION_CODE" ] || die "无法从 gradle.properties 读取 versionCode"

# tag 必须与 APK versionName 一致（App 检查更新时显示的正是 tag 去掉前导 v）。
# 本机构建 versionName 形如 0972f67d-alpha-hw，故 tag = v0972f67d-alpha-hw。
# App 已识别此类 commit-hash tag 并映射到固定 versionCode（见 UpdateInfo.kt）。
TAG="${TAG:-v${VERSION_NAME}}"
if ! [[ "$TAG" =~ ^v[0-9a-f]{6,}-alpha-hw.*$ ]]; then
    die "tag 必须为 v<versionName>（当前期望: v${VERSION_NAME}），否则 App 显示版本与 APK 不一致"
fi
say "版本: $VERSION_NAME ($VERSION_CODE)  tag: $TAG"

# 1. 构建两个单 ABI APK（分开发布以减小单包体积）
say "构建 arm64 单架构包 ..."
./build-release.sh arm64 || die "arm64 构建失败"
[ -f "$ROOT/$APK_ARM64" ] || die "构建产物缺失: $APK_ARM64"
say "构建 arm32 单架构包 ..."
./build-release.sh arm32 || die "arm32 构建失败"
[ -f "$ROOT/$APK_ARM32" ] || die "构建产物缺失: $APK_ARM32"

# 2. 生成 release notes（App 更新时会显示）
NOTES="release-notes.md"
cat > "$NOTES" <<EOF
# Magisk Alpha $VERSION_NAME — 华为/麒麟专用版

## 本版本

**Zygisk 保持上游原版实现**
- Zygisk 开关与模块加载逻辑完全沿用上游 Alpha 源码标准行为，能开能关，不做额外干预
- 设置中开启内置 Zygisk 即按原版方式正常加载 Zygisk 模块（如 LSPosed），关闭则不加载
- 使用第三方 Zygisk（如 ZygiskNext）时请在设置中关闭内置 Zygisk，二者二选一，避免双重注入导致环境异常

**既有修复**
- sepolicy 双保险（LD_PRELOAD + selinuxfs 劫持），修复华为/麒麟 28.1 之后不可用
- ramdisk / rec_ramdisk 优先识别，适配内核与 ramdisk 分离设备
- 直接安装分区选择弹窗，默认选中已修补分区
- Root 修复：白名单模式，关闭在华为设备会误判的 check-client（仅启用 su-check-db），未授权应用拿不到 root
- 保留 Alpha 行为：内置 Zygisk 伪装 heapprofd_client.so、无 addon.d

**分架构发布（减小体积）**
- \`-arm64.apk\`：仅 arm64-v8a，适合 64 位设备（推荐）
- \`-arm32.apk\`：仅 armeabi-v7a，适合 32 位设备
- App 检查更新时会自动按设备架构下载对应包

版本: \`$VERSION_NAME\`  code: \`$VERSION_CODE\`

## 安装
下载与设备架构对应的 APK 直接安装；App 内检查更新会自动选择正确的包。
若要刷入，请在 App 内选择 ramdisk 分区修补后刷入。
使用第三方 Zygisk 时请在设置中关闭内置 Zygisk；两者二选一，不要同时开启。
详情见仓库 README。
EOF
say "已生成 $NOTES"

# 3. 校验和
sha256sum "$APK_ARM64" "$APK_ARM32" > apks.sha256
cat apks.sha256

# 4. 打 tag（若不存在）
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
    warn "tag $TAG 已存在，跳过打 tag"
else
    git tag -a "$TAG" -m "Magisk Alpha $VERSION_NAME for Huawei/Kirin"
    say "已打 tag: $TAG"
fi

say "完成。请上传以下文件到 GitHub Release（tag: $TAG）："
say "  - $APK_ARM64"
say "  - $APK_ARM32"
say "  - $NOTES（作为 release body）"
say "  - apks.sha256（可选）"

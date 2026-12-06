#!/usr/bin/env bash
# update-source.sh — 让本仓库的源码跟上上游 Magisk Alpha 更新
#
# 原理：本仓库 = 上游 vvb2060/Magisk + 华为适配定制改动。
# 脚本从上游拉取最新代码，把"定制改动"作为补丁重新套用到新的上游基线上，
# 从而在不丢失华为修复的前提下获得上游更新。
#
# 用法：
#   ./update-source.sh            # 同步到上游 master 最新并套用定制
#   ./update-source.sh <tag|sha>  # 同步到指定上游 ref
#   DRY_RUN=1 ./update-source.sh  # 只预览，不改工作区
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

say()  { printf '\033[1;32m[*]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*"; exit 1; }

UPSTREAM_REMOTE="upstream"
UPSTREAM_URL="${UPSTREAM_URL:-https://github.com/vvb2060/Magisk.git}"
UPSTREAM_REF="${1:-master}"
BASELINE_FILE=".upstream-baseline"   # 记录上次套用补丁时的上游 commit

git rev-parse --is-inside-work-tree >/dev/null 2>&1 || die "当前目录不是 git 仓库"

# 工作区必须干净，否则补丁生成会混入未提交内容
if [ -n "$(git status --porcelain)" ]; then
    die "工作区不干净，请先 git commit 或 git stash 后再运行"
fi

# 1. 确保 upstream remote 存在
if ! git remote get-url "$UPSTREAM_REMOTE" >/dev/null 2>&1; then
    say "添加上游 remote: $UPSTREAM_URL"
    git remote add "$UPSTREAM_REMOTE" "$UPSTREAM_URL"
else
    say "更新上游 remote 地址"
    git remote set-url "$UPSTREAM_REMOTE" "$UPSTREAM_URL"
fi

# 2. 拉取上游（不限制深度，保证能找到 merge-base）
say "拉取上游 $UPSTREAM_REF ..."
git fetch --unshallow "$UPSTREAM_REMOTE" "$UPSTREAM_REF" 2>/dev/null || \
    git fetch "$UPSTREAM_REMOTE" "$UPSTREAM_REF" || die "拉取上游失败"
UPSTREAM_HEAD="$(git rev-parse FETCH_HEAD)"
say "上游最新: $UPSTREAM_HEAD"

# 3. 确定定制补丁的基线
if [ -f "$BASELINE_FILE" ]; then
    BASE="$(cat "$BASELINE_FILE")"
else
    # 首次运行：用当前分支与上游的共同祖先作为基线
    BASE="$(git merge-base HEAD "$UPSTREAM_HEAD" 2>/dev/null || true)"
    if [ -z "$BASE" ]; then
        # 若历史不连通，回退到当前 HEAD（定制所基于的提交）
        BASE="$(git rev-parse HEAD)"
        warn "历史不连通，使用当前 HEAD 作为基线: $BASE"
    fi
fi
[ "$BASE" = "$UPSTREAM_HEAD" ] && { say "已是最新上游，无需更新"; exit 0; }

say "定制基线: $BASE"

# 4. 生成"定制改动"补丁：当前 HEAD 相对基线，排除 submodule 内容
CUSTOM_PATCH="$(mktemp)"
git diff --binary "$BASE" HEAD -- . \
    ':(exclude)native/src/external' > "$CUSTOM_PATCH"
COUNT="$(grep -c '^diff --git' "$CUSTOM_PATCH" || true)"
say "定制改动补丁: $COUNT 个文件"

if [ "${DRY_RUN:-0}" = "1" ]; then
    say "DRY_RUN：补丁已生成于 $CUSTOM_PATCH，未修改工作区"
    exit 0
fi

# 5. 在上游基线上套用定制补丁
say "将上游代码合并到工作区 ..."
# 用上游文件覆盖工作区（保留本仓库 .git 与 submodule 指针）
git checkout "$UPSTREAM_HEAD" -- . 2>/dev/null || {
    # 浅克隆可能没有上游全部对象：退化为按路径覆盖
    git read-tree --reset -u "$UPSTREAM_HEAD"
}
git read-tree --reset -u "$UPSTREAM_HEAD"

say "套用定制补丁 ..."
if git apply --3way "$CUSTOM_PATCH" 2>/dev/null; then
    say "补丁套用成功（3-way）"
elif git apply "$CUSTOM_PATCH"; then
    say "补丁套用成功"
else
    warn "补丁存在冲突，已保留冲突标记，请手动解决后 git add 并提交"
    echo "补丁文件保留在: $CUSTOM_PATCH"
    exit 1
fi

# 6. 记录新基线
echo "$UPSTREAM_HEAD" > "$BASELINE_FILE"
git add -A
rm -f "$CUSTOM_PATCH"

say "完成。定制改动已重新套用到上游 $UPSTREAM_HEAD"
say "请检查 git diff，确认无误后提交："
say "  git commit -m 'chore: sync upstream to $UPSTREAM_HEAD'"

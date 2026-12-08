#!/usr/bin/env bash
# Magisk Alpha (Huawei compat) 一键构建脚本
# 输出:
#   ./build-release.sh            -> 双 ABI 统一包 Magisk-Alpha-0972f67d-alpha-hw.apk
#   ./build-release.sh arm64      -> Magisk-Alpha-0972f67d-alpha-hw-arm64.apk (仅 arm64-v8a)
#   ./build-release.sh arm32      -> Magisk-Alpha-0972f67d-alpha-hw-arm32.apk (仅 armeabi-v7a)
# 分 ABI 构建用于减小单包体积；App 会按设备架构自动选择对应 asset。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

say()  { printf '\033[1;32m[*]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*"; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*"; exit 1; }

# 目标 ABI：默认双 ABI；可传 arm64 / arm32 生成单架构包
ABI_TARGET="${1:-all}"
case "$ABI_TARGET" in
    all|both|universal)
        ABI_LIST="arm64-v8a,armeabi-v7a"
        OUTPUT="Magisk-Alpha-0972f67d-alpha-hw.apk"
        ;;
    arm64|arm64-v8a|aarch64)
        ABI_LIST="arm64-v8a"
        OUTPUT="Magisk-Alpha-0972f67d-alpha-hw-arm64.apk"
        ;;
    arm32|armv7|armeabi-v7a)
        ABI_LIST="armeabi-v7a"
        OUTPUT="Magisk-Alpha-0972f67d-alpha-hw-arm32.apk"
        ;;
    *) die "未知 ABI 目标: $ABI_TARGET（可选: all / arm64 / arm32）" ;;
esac
say "构建目标: $ABI_TARGET → $OUTPUT (abiList=$ABI_LIST)"

# 构建配置（config.prop 被上游 .gitignore 忽略，此处显式写入，保证 clone 后版本/ABI 正确）
cat > "$ROOT/config.prop" <<EOF
abiList=$ABI_LIST
version=0972f67d-alpha-hw
versionCode=31100
EOF

########################################
# 1. 基础工具
########################################
say "检查 Python 3 ..."
command -v python3 >/dev/null || die "未找到 python3，请先安装 Python 3.10+"
PY_VER="$(python3 -c 'import sys; print(sys.version_info >= (3, 10))')"
[ "$PY_VER" = "True" ] || die "Python 版本过低，需要 3.10+"

########################################
# 2. JDK 25（AGP 9.4.1 要求）
########################################
say "检查 JDK 25 ..."
find_jdk25() {
    if [ -n "${JAVA_HOME:-}" ] && [ -x "$JAVA_HOME/bin/javac" ]; then
        if "$JAVA_HOME/bin/javac" -version 2>&1 | grep -q 'javac 25'; then
            echo "$JAVA_HOME"; return
        fi
    fi
    if command -v javac >/dev/null && javac -version 2>&1 | grep -q 'javac 25'; then
        dirname "$(dirname "$(readlink -f "$(command -v javac)")")"; return
    fi
    local c
    for c in /root/jdk25/jdk-25 /opt/jdk-25 /usr/lib/jvm/java-25-openjdk-amd64 /usr/lib/jvm/java-25-openjdk; do
        if [ -x "$c/bin/javac" ] && "$c/bin/javac" -version 2>&1 | grep -q 'javac 25'; then
            echo "$c"; return
        fi
    done
}
JDK25="$(find_jdk25 || true)"
if [ -z "$JDK25" ]; then
    warn "未找到 JDK 25，尝试自动下载 Temurin JDK 25 ..."
    JDK_ROOT="${JDK25_INSTALL_DIR:-$ROOT/.toolchain}"
    mkdir -p "$JDK_ROOT"
    if [ ! -x "$JDK_ROOT/jdk-25/bin/javac" ]; then
        ARCH="$(uname -m)"
        case "$ARCH" in
            x86_64) JDK_ARCH=x64 ;;
            aarch64) JDK_ARCH=aarch64 ;;
            *) die "不支持的架构 $ARCH，请手动安装 JDK 25 并设置 JAVA_HOME" ;;
        esac
        JDK_URL="https://api.adoptium.net/v3/binary/latest/25/ga/linux/${JDK_ARCH}/jdk/hotspot/normal/eclipse"
        curl -fL --retry 3 -o "$JDK_ROOT/jdk25.tar.gz" "$JDK_URL" \
            || die "JDK 25 下载失败，请手动安装并设置 JAVA_HOME"
        tar -xzf "$JDK_ROOT/jdk25.tar.gz" -C "$JDK_ROOT"
        rm -f "$JDK_ROOT/jdk25.tar.gz"
        JDK_DIR="$(find "$JDK_ROOT" -maxdepth 1 -type d -name 'jdk-25*' | head -1)"
        [ -n "$JDK_DIR" ] && mv "$JDK_DIR" "$JDK_ROOT/jdk-25"
    fi
    JDK25="$JDK_ROOT/jdk-25"
    [ -x "$JDK25/bin/javac" ] || die "JDK 25 安装失败"
fi
export JAVA_HOME="$JDK25"
export PATH="$JAVA_HOME/bin:$PATH"
say "JDK: $JAVA_HOME ($(javac -version 2>&1))"

########################################
# 3. Android SDK
########################################
say "检查 Android SDK ..."
find_sdk() {
    if [ -n "${ANDROID_HOME:-}" ] && [ -d "$ANDROID_HOME/platforms" ]; then echo "$ANDROID_HOME"; return; fi
    if [ -n "${ANDROID_SDK_ROOT:-}" ] && [ -d "$ANDROID_SDK_ROOT/platforms" ]; then echo "$ANDROID_SDK_ROOT"; return; fi
    local c
    for c in /root/android-sdk "$HOME/Android/Sdk" /opt/android-sdk /usr/local/android-sdk; do
        [ -d "$c/platforms" ] && { echo "$c"; return; }
    done
}
SDK="$(find_sdk || true)"
[ -n "$SDK" ] || die "未找到 Android SDK，请安装 Android SDK 并设置 ANDROID_HOME（需 platform 37）"
export ANDROID_HOME="$SDK"
export ANDROID_SDK_ROOT="$SDK"
say "SDK: $ANDROID_HOME"

# 可选：若宿主网络需代理 CA，可通过 JAVA_TOOL_OPTIONS 注入，例如：
#   export JAVA_TOOL_OPTIONS="-Djavax.net.ssl.trustStore=/path/to/cacerts -Djavax.net.ssl.trustStorePassword=changeit"
# 脚本不会把任何本机证书路径写死进源码。

########################################
# 4. Magisk ONDK (r30.1) + 自带 Rust
########################################
if [ ! -f "$ANDROID_HOME/ndk/magisk/ONDK_VERSION" ] || \
   [ "$(cat "$ANDROID_HOME/ndk/magisk/ONDK_VERSION" 2>/dev/null)" != "r30.1" ]; then
    say "安装 Magisk ONDK r30.1 ..."
    python3 build.py ndk || die "ONDK 安装失败"
fi
say "ONDK: $(cat "$ANDROID_HOME/ndk/magisk/ONDK_VERSION")"

########################################
# 5. 构建 release（native + app）
########################################
say "开始构建 release native binaries (仅 ARM64 / ARM32) ..."
python3 build.py -r native || die "native 构建失败"
say "开始构建 release APK ..."
python3 build.py -r app || die "APK 构建失败"

########################################
# 6. 输出产物
########################################
APK="$ROOT/out/app-release.apk"
[ -f "$APK" ] || die "构建完成但未找到 out/app-release.apk"

# 体积优化：Gradle 产物 so 带调试符号（单个 libmagiskboot.so 约 3MB），
# 这里先 llvm-strip 去掉符号表，再用最大压缩重打包，最后 zipalign + 重签名。
# 注意：APK 已带 V2 签名，重打包后必须重新签名，否则签名失效。
# Release 签名优先使用仓库内 platform 密钥（release-keys/），否则回退 debug keystore。
ZIPALIGN="$(find "$ANDROID_HOME/build-tools" -name zipalign -type f 2>/dev/null | sort -V | tail -1)"
APKSIGNER="$(find "$ANDROID_HOME/build-tools" -name apksigner -type f 2>/dev/null | sort -V | tail -1)"
LLVM_STRIP="$(find "$ANDROID_HOME/ndk" -path '*/llvm/prebuilt/*/bin/llvm-strip' -type f 2>/dev/null | head -1)"
[ -n "$LLVM_STRIP" ] || LLVM_STRIP="$(command -v llvm-strip || true)"
SIGN_KEY="${RELEASE_KEY:-$ROOT/release-keys/platform.pk8}"
SIGN_CERT="${RELEASE_CERT:-$ROOT/release-keys/platform.x509.pem}"
DEBUG_KS="${DEBUG_KEYSTORE:-$HOME/.android/debug.keystore}"

# Alpha 官方签名方案：仅 V2 scheme（v1/v3/v3.1/v3.2/v4 全部关闭）
# 官方 Alpha APK: V1=false, V2=true, V3=false, V3.1=false, V3.2=false, V4=false
# 注：apksigner 的 --v3-signing-enabled false 会同时禁用 v3/v3.1/v3.2（同属 v3 块）
SIGN_SCHEME_ARGS=(
    --v1-signing-enabled false
    --v2-signing-enabled true
    --v3-signing-enabled false
    --v4-signing-enabled false
)

sign_apk() {
    local in="$1" out="$2"
    if [ -f "$SIGN_KEY" ] && [ -f "$SIGN_CERT" ]; then
        say "签名方式: platform 密钥 + Alpha 官方 V2-only 签名方案"
        "$APKSIGNER" sign "${SIGN_SCHEME_ARGS[@]}" \
            --key "$SIGN_KEY" --cert "$SIGN_CERT" --out "$out" "$in"
    elif [ -f "$DEBUG_KS" ]; then
        warn "未找到 platform 密钥，回退 debug keystore 签名"
        "$APKSIGNER" sign "${SIGN_SCHEME_ARGS[@]}" \
            --ks "$DEBUG_KS" --ks-pass pass:android --key-pass pass:android \
            --out "$out" "$in"
    else
        die "未找到任何可用签名密钥（platform 或 debug keystore）"
    fi
}

if [ -n "$ZIPALIGN" ] && [ -n "$APKSIGNER" ] && [ -n "$LLVM_STRIP" ]; then
    say "体积优化: llvm-strip + 最大压缩 + zipalign + apksigner 重签名 ..."
    TMPDIR="$(mktemp -d)"
    (cd "$TMPDIR" && unzip -q "$APK")
    find "$TMPDIR/lib" -name '*.so' -type f -print0 2>/dev/null | \
        xargs -0 -r "$LLVM_STRIP" --strip-unneeded 2>/dev/null || true
    # zopfli 无损重压缩（相同 deflate 格式，解压性能不变，体积比 zlib-9 更小）；
    # baseline.prof/profm 必须保持 STORED（AOT 直接读取，压缩会损害启动性能）。
    python3 - "$TMPDIR" "$APK" <<'PY'
import sys, zipfile, pathlib, struct, zlib
try:
    from zopfli.zlib import compress as _zopfli
except ImportError:
    _zopfli = None
root, src = pathlib.Path(sys.argv[1]), pathlib.Path(sys.argv[2])
out = root / 'repacked.apk'
STORED = {'assets/dexopt/baseline.prof', 'assets/dexopt/baseline.profm'}

def deflate(data):
    if _zopfli is not None:
        return _zopfli(data, numiterations=10)[2:-4]   # strip zlib hdr/adler -> raw deflate
    return zlib.compress(data, 9)[2:-4]

zin = zipfile.ZipFile(src)
fh = open(out, 'wb'); central = []; offset = 0
# 先用解压后的目录树数据覆盖 zip 内条目（so 已 llvm-strip）
for item in zin.infolist():
    p = root / item.filename
    data = p.read_bytes() if p.is_file() else zin.read(item.filename)
    name = item.filename.encode('utf-8')
    crc = zlib.crc32(data) & 0xffffffff
    if item.filename in STORED:
        method, comp = 0, data
    else:
        method, comp = 8, deflate(data)
    lfh = struct.pack('<IHHHHHIIIHH', 0x04034b50, item.extract_version, item.flag_bits,
                      method, item.date_time[4], item.date_time[5], crc,
                      len(comp), len(data), len(name), 0)
    fh.write(lfh); fh.write(name); fh.write(comp)
    cdh = struct.pack('<IHHHHHHIIIHHHHHII', 0x02014b50, item.create_version, item.extract_version,
                      item.flag_bits, method, item.date_time[4], item.date_time[5], crc,
                      len(comp), len(data), len(name), 0, 0, 0, 0, item.external_attr, offset)
    central.append((name, cdh)); offset += len(lfh) + len(name) + len(comp)
cd_start = offset
for name, cdh in central:
    fh.write(cdh); fh.write(name)
cd_size = sum(len(cdh) + len(name) for name, cdh in central)
fh.write(struct.pack('<IHHHHIIH', 0x06054b50, 0, 0, len(central), len(central), cd_size, cd_start, 0))
fh.close()
PY
    "$ZIPALIGN" -f -p 4 "$TMPDIR/repacked.apk" "$TMPDIR/aligned.apk"
    sign_apk "$TMPDIR/aligned.apk" "$ROOT/$OUTPUT"
    rm -rf "$TMPDIR"
    "$APKSIGNER" verify "$ROOT/$OUTPUT" || die "重签名校验失败"
    rm -f "$ROOT/$OUTPUT.idsig"
else
    warn "缺少 llvm-strip/zipalign/apksigner，跳过体积优化，仅重签名"
    TMPAPK="$(mktemp)"
    [ -n "$APKSIGNER" ] || die "未找到 apksigner，无法签名"
    [ -n "$ZIPALIGN" ] || cp "$APK" "$TMPAPK"
    [ -z "$ZIPALIGN" ] || "$ZIPALIGN" -f -p 4 "$APK" "$TMPAPK"
    sign_apk "$TMPAPK" "$ROOT/$OUTPUT"
    rm -f "$TMPAPK" "$ROOT/$OUTPUT.idsig"
fi

SIZE="$(du -h "$ROOT/$OUTPUT" | cut -f1)"
say "完成: $ROOT/$OUTPUT ($SIZE)"
sha256sum "$ROOT/$OUTPUT"

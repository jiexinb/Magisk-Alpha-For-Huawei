# Magisk Alpha 0972f67d-alpha-hw — 华为/麒麟适配版

基于 `vvb2060/Magisk` v31.1（上游 commit `0972f67d`）源码二次构建，专为华为/麒麟等内核与 ramdisk 分离的设备适配。

## 版本身份（对齐官方 Alpha）

| 项 | 值 |
|---|---|
| 包名 | `io.github.vvb2060.magisk` |
| versionName | `0972f67d-alpha-hw` |
| versionCode | `31100` |
| 应用标签 | `Alpha` |
| 发布通道 | Release |
| 支持 ABI | `arm64-v8a`、`armeabi-v7a`（已移除 x86 / x86_64） |
| 签名 | platform 密钥，Alpha 官方 V2-only 方案（v1/v3/v4 关闭） |

## 核心修复

1. **sepolicy 双保险（华为可用）**：恢复 commit `c9eac0c` 之前的实现——LD_PRELOAD 通过 `dlsym(RTLD_NEXT, "security_load_policy")` 调用真实函数，同时建立 selinuxfs 劫持（`/sys/fs/selinux/load`、`enforce`）。即使华为把 `security_load_policy` 静态编译进 init、LD_PRELOAD 符号覆盖失效，policy 仍会落到被劫持的 load 节点上。
2. **ramdisk 优先识别**：修补与刷写时按 `ramdisk` → `rec_ramdisk/recovery_ram*` → `init_boot` → `boot` 顺序探测；分区列表扩展 9 类可刷分区，自动移除设备上不存在的分区。
3. **直接安装分区选择弹窗**：点击“直接安装”立即弹窗，后台异步扫描；默认选中已带 Magisk 的分区；弹窗文案支持简繁中英。
4. **Root 修复 + 白名单授权（华为兼容）**：`native/src/core/Cargo.toml` 的 `default` 仅启用 `["su-check-db"]`（白名单核心）——默认拒绝，任何应用要拿 root 必须先在 App「超级用户」里由用户授权。`check-client` 刻意关闭：它在华为/麒麟 ramdisk 分离设备上以 `/proc/<pid>/exe` 的 st_dev/st_ino 比对 su 客户端与 magiskd 二进制，两者 inode 不同会导致包括 manager 在内的所有非 root 客户端在授权判定前就被 `ACCESS_DENIED`，表现为 root 全掉、Magisk Logs 返回 -1。`check-signature` 为空 feature 无代码引用，保持关闭以兼容用户自定义密钥签名的 Alpha manager，避免 App 被强制卸载。
5. **Zygisk 保持上游原版实现**：Zygisk 的开关与模块加载逻辑完全沿用上游 Alpha 源码的标准行为，能开能关，不做额外干预。在设置中开启内置 Zygisk 即按原版方式加载 Zygisk 模块，关闭则不加载；如需使用第三方 Zygisk（如 ZygiskNext）请在设置中关闭内置 Zygisk，二者二选一，避免双重注入导致环境异常。内置 Zygisk 伪装为 `heapprofd_client.so`；无 addon.d；不主动申请通知权限；还原后删除备份。

## 交付内容

- `Magisk-Alpha-0972f67d-alpha-hw.apk`：Release APK
- `Magisk-Alpha-v31.1-source.tar.gz`：完整源码包
- `README.md`：中英双语说明

## 一键构建

环境要求：Linux、Python 3.10+、JDK 25、Android SDK（platform 37）、网络（首次需下载 Magisk ONDK r30.1）。

```bash
cd Magisk-Alpha
./build-release.sh
```

脚本自动完成：工具链探测与缺失组件安装 → ONDK 自检 → native release 构建 → APK release 构建 → 输出 `Magisk-Alpha-0972f67d-alpha-hw.apk`。

产物体积约 5.8 MB。脚本内置体积优化：`llvm-strip` 去除 so 调试符号 → 最大压缩重打包（baseline.prof/profm 保持 STORED） → 4K `zipalign` 对齐 → `apksigner` 用仓库内 platform 密钥按 Alpha 官方 V2-only 方案重签。缺少任一优化工具时自动降级为仅重签名，仍输出可安装 APK。

## 校验

```bash
sha256sum Magisk-Alpha-0972f67d-alpha-hw.apk
apksigner verify --print-certs Magisk-Alpha-0972f67d-alpha-hw.apk
```

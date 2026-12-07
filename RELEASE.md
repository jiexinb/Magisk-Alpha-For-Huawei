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
| 签名 | Android Debug（源码未配置正式 keystore） |

## 核心修复

1. **sepolicy 双保险（华为可用）**：恢复 commit `c9eac0c` 之前的实现——LD_PRELOAD 通过 `dlsym(RTLD_NEXT, "security_load_policy")` 调用真实函数，同时建立 selinuxfs 劫持（`/sys/fs/selinux/load`、`enforce`）。即使华为把 `security_load_policy` 静态编译进 init、LD_PRELOAD 符号覆盖失效，policy 仍会落到被劫持的 load 节点上。
2. **ramdisk 优先识别**：修补与刷写时按 `ramdisk` → `rec_ramdisk/recovery_ram*` → `init_boot` → `boot` 顺序探测；分区列表扩展 9 类可刷分区，自动移除设备上不存在的分区。
3. **直接安装分区选择弹窗**：点击“直接安装”立即弹窗，后台异步扫描；默认选中已带 Magisk 的分区；弹窗文案支持简繁中英。
4. **移除 su 签名校验**：关闭 `check-signature`、`check-client`、`su-check-db` 三个 feature，删除证书校验逻辑，避免“不认 su”。
5. **保留 Alpha 原生行为**：Zygisk 伪装为 `heapprofd_client.so`；无 addon.d；不主动申请通知权限；还原后删除备份。

## 交付内容

- `Magisk-Alpha/`：完整源码（含全部修改与一键构建脚本 `build-release.sh`）
- `Magisk-Alpha-0972f67d-alpha-hw.apk`：Release APK
- `huawei-compat.patch`：核心修复补丁（可 `git apply`）
- `修改说明.md`：详细改动说明
- `RELEASE.md`：本说明

## 一键构建

环境要求：Linux、Python 3.10+、JDK 25、Android SDK（platform 37）、网络（首次需下载 Magisk ONDK r30.1）。

```bash
cd Magisk-Alpha
./build-release.sh
```

脚本自动完成：工具链探测与缺失组件安装 → ONDK 自检 → native release 构建 → APK release 构建 → 输出 `Magisk-Alpha-0972f67d-alpha-hw.apk`。

产物体积约 5.8 MB。脚本内置体积优化：`llvm-strip` 去除 so 调试符号 → 最大压缩重打包 → `zipalign` 对齐 → `apksigner` 用同一 debug keystore 重签（V3 签名完整）。缺少任一工具时自动跳过优化，直接输出原始可安装 APK。

## 校验

```bash
sha256sum Magisk-Alpha-0972f67d-alpha-hw.apk
apksigner verify --print-certs Magisk-Alpha-0972f67d-alpha-hw.apk
```

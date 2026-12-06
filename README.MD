# Magisk Alpha · 华为/麒麟专用版

> **简体中文** | [English](#english)

这是一个基于 **Magisk Alpha v31.1**（`vvb2060/Magisk`，上游 commit `0972f67d`）二次构建的**华为/麒麟设备专用版本**，专门修复上游 28.1 之后华为设备无法使用的问题。

This is a **Huawei / Kirin–specific build** of **Magisk Alpha v31.1** (based on `vvb2060/Magisk`, upstream commit `0972f67d`). It specifically fixes the breakage that affected Huawei devices in versions after 28.1.

---

## 为什么需要这个版本 / Why this build exists

上游 commit `c9eac0c`（包含在 28.1 及之后）把 2SI 设备的 sepolicy 处理改为**仅用 LD_PRELOAD** 覆盖 `security_load_policy`。华为/麒麟设备把 `security_load_policy` **静态编译进了 init**，导致符号覆盖失效，sepolicy 无法打补丁，最终表现为：刷入后 App 显示“未安装”、`su` 提示 `Permission denied`。

参考 [topjohnwu/Magisk#9950](https://github.com/topjohnwu/Magisk/issues/9950)。

Upstream commit `c9eac0c` (included from 28.1 onward) switched sepolicy handling on 2SI devices to **LD_PRELOAD-only** overriding of `security_load_policy`. Huawei / Kirin devices **statically compile `security_load_policy` into `init`**, so the symbol override never takes effect and sepolicy is left unpatched. The result: the app reports "Not installed" after flashing and `su` returns `Permission denied`.

See [topjohnwu/Magisk#9950](https://github.com/topjohnwu/Magisk/issues/9950).

---

## 本版本做了什么 / What this build changes

| 简体中文 | English |
|---|---|
| **sepolicy 双保险**：LD_PRELOAD 通过 `dlsym(RTLD_NEXT, ...)` 调用真实函数，同时建立 selinuxfs 劫持（`/sys/fs/selinux/load`、`enforce`），无论符号覆盖是否生效，policy 都会落到被劫持节点 | **Dual-path sepolicy**: LD_PRELOAD calls the real function via `dlsym(RTLD_NEXT, ...)` while also hijacking selinuxfs (`/sys/fs/selinux/load`, `enforce`) — policy is patched whether or not the symbol override works |
| **ramdisk 优先**：按 `ramdisk` → `rec_ramdisk/recovery_ram*` → `init_boot` → `boot` 顺序探测，适配内核与 ramdisk 分离的华为设备 | **Ramdisk-first**: detects in the order `ramdisk` → `rec_ramdisk/recovery_ram*` → `init_boot` → `boot`, matching Huawei's split kernel/ramdisk layout |
| **分区选择弹窗**：点击“直接安装”立即弹窗，后台异步扫描，默认选中已带 Magisk 的分区 | **Partition picker**: tapping "Direct install" opens the dialog instantly, scans asynchronously, and preselects the already-patched partition |
| **移除 su 签名校验**：关闭 `check-signature` / `check-client` / `su-check-db`，避免“不认 su” | **su checks removed**: `check-signature` / `check-client` / `su-check-db` disabled to avoid "su not recognized" |
| **保留 Alpha 原生行为**：Zygisk 伪装为 `heapprofd_client.so`，无 addon.d，不主动申请通知权限 | **Alpha traits kept**: Zygisk disguised as `heapprofd_client.so`, no addon.d, no proactive notification permission request |

---

## 版本信息 / Version identity

| 项 / Item | 值 / Value |
|---|---|
| 包名 / Package | `io.github.vvb2060.magisk` |
| versionName | `0972f67d-alpha` |
| versionCode | `31100` |
| 应用标签 / Label | `Alpha` |
| 支持 ABI | `arm64-v8a`, `armeabi-v7a` |
| 适用设备 / Target devices | 华为 / 麒麟（尤其内核与 ramdisk 分离的设备）· Huawei / Kirin, especially split kernel/ramdisk devices |

---

## 一键构建 / One-click build

需要 Linux、Python 3.10+、JDK 25、Android SDK（platform 37）和网络（首次需下载 ONDK）。脚本会自动探测工具链、安装缺失组件，输出 `Magisk-Alpha-v31.1-huawei.apk`。

Requires Linux, Python 3.10+, JDK 25, Android SDK (platform 37) and network access (ONDK is downloaded on first run). The script auto-detects the toolchain, installs missing components, and produces `Magisk-Alpha-v31.1-huawei.apk`.

```bash
./build-release.sh
```

详细说明见 [`RELEASE.md`](RELEASE.md)，中文改动细节见 [`修改说明.md`](修改说明.md)。
See [`RELEASE.md`](RELEASE.md) for details and [`修改说明.md`](修改说明.md) for the Chinese change log.

---

## 获取更新 / Getting updates

**软件更新（App）**：App 的“检查更新”已指向本仓库的 [Releases](https://github.com/jiexinb/Magisk-Alpha-For-Huawei/releases)。当发布新版本（tag 形如 `v31.1-alpha-huawei`）后，App 内点击“检查更新”即可看到并下载新 APK。发布新版请用 `publish-release.sh`，它会自动打 tag 并生成 release notes / 校验和。

**源码更新**：运行 `update-source.sh`，从上游 `vvb2060/Magisk` 拉取最新代码，并把本仓库的华为适配定制补丁重新套用，从而在不丢失定制的前提下获得上游更新。

```bash
./update-source.sh              # 同步上游最新并套用定制
DRY_RUN=1 ./update-source.sh    # 仅预览
./release.sh                    # 构建 + 打 tag + 生成 release notes
```

**App updates**: the in-app "Check for updates" now points to this repository's [Releases](https://github.com/jiexinb/Magisk-Alpha-For-Huawei/releases). Once a new version is published (tag like `v31.1-alpha-huawei`), tap "Check for updates" in the app to see and download the new APK. Use `publish-release.sh` to publish — it tags the commit and generates release notes / checksums.

**Source updates**: run `update-source.sh` to pull the latest upstream `vvb2060/Magisk` and re-apply this repository's Huawei-specific patch, so you get upstream changes without losing the customization.

---

<a id="english"></a>

## English

This repository is a **Huawei / Kirin–specific build of Magisk Alpha v31.1**, derived from `vvb2060/Magisk` (upstream commit `0972f67d`). It restores the pre-`c9eac0c` **dual-path sepolicy** implementation: LD_PRELOAD resolves the real `security_load_policy` via `dlsym(RTLD_NEXT, ...)` while selinuxfs (`/sys/fs/selinux/load`, `enforce`) is hijacked as a fallback — essential for Huawei/Kirin devices that statically link `security_load_policy` into `init`.

It also prioritizes `ramdisk` / `rec_ramdisk` partitions over `boot`, adds an instant partition-selection dialog with the patched partition preselected, removes su signature/client/db checks, and preserves Alpha-specific behavior (Zygisk as `heapprofd_client.so`, no addon.d, no proactive notification prompt).

Run `./build-release.sh` to build the release APK. Identity: `io.github.vvb2060.magisk` / `0972f67d-alpha` / `31100` / label `Alpha`.

---

## License

    Magisk, including all git submodules are free software:
    you can redistribute it and/or modify it under the terms of the
    GNU General Public License as published by the Free Software Foundation,
    either version 3 of the License, or (at your option) any later version.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with this program.  If not, see <http://www.gnu.org/licenses/>.

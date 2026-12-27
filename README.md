# 荣耀60 谷歌服务恢复（Honor 60 GMS Restore）

面向 **HONOR 60（LSA-AN00）/ MagicOS 8.0（Android 14）** 临时 Root 环境的谷歌服务恢复管理器 App 与部署脚本，基于 [smr518/google-services-restore](https://github.com/smr518/google-services-restore)（Apache-2.0）改造。

> [!IMPORTANT]
> **这不是“装一次永久生效”的方案，也不包含任何提权/漏洞工具。**  
> 本项目仅在手机通过第三方工具获取临时 Root 后，将 GSF / GMS / Google Play 商店作为系统特权应用临时挂载到内存中。**整机重启后，临时 Root 与内存挂载均会失效**，需重新获取临时 Root 后再点一次「一键恢复」。

---

## 支持范围与实测说明（诚实口径）

| 设备型号 | 系统版本 | 挂载引擎 | 验证状态 |
| --- | --- | --- | --- |
| 荣耀 60 (`LSA-AN00`) | `MagicOS 8.0.0.224` (`C00E222R8P3`) | **tmpfs + bind 合并**（仅重启 `system_server`） | **已真机实测通过**（三件套 SYSTEM + PRIVILEGED，Play 商店登录成功） |
| 荣耀 60 (`LSA-AN00`) | `MagicOS 8.0.0.221` (`C00E220R8P3`) | **OverlayFS**（自动沿用上游实测路径） | **上游 v1.0.x 已实测**；本分支未在 221 真机复测 |
| 其他 Android 14+ (`SDK34+`) & `arm64-v8a` 设备 | 其他小版本 / 荣耀60 Pro / 荣耀70 等 | **tmpfs + bind 合并** | **未实测**；App 内提供高危二次确认后可尝鲜，风险自负 |

> **未实测设备仍可尝鲜，但必须先读 [docs/USAGE_NOTICE.md](docs/USAGE_NOTICE.md)。** 已知有 `荣耀50 NTH-AN00 / 8.0.0.224(C00E222R5P6)` 用户走未实测 Bind 路径时，`system_server` 未能重新启动并整机重启；重启后挂载消失，GSF 缺失，恢复未完成。该机型不在支持范围，不要反复尝试。

### 未实测设备使用须知（摘要）

- 先备份/保存工作，确保能长按电源键强制重启；不要在主力机或处理重要事务时尝试。
- 只使用官方 GhostLock + KernelSU 获取临时 Root，不要同时使用其他 Google 安装器或改包。
- 点击“一键恢复”后给系统 **1–3 分钟**；失败后先强制重启、重新获取临时 Root，再点“检查状态”和“复制脱敏诊断日志”，**不要连续重试**。
- 规范反馈必须提供：机型与完整系统版本；临时 Root 工具及版本；本次点击的按钮、等待时长、手机是自动重启还是手动重启；之前装过哪些 Google 组件/安装器；脱敏诊断日志全文。完整模板见 [docs/USAGE_NOTICE.md](docs/USAGE_NOTICE.md)。
- 不会判断日志？App 辅助区有 **“复制给 AI 的求助模板（含诊断日志）”**，补全其中的空项后可直接粘贴给任意 AI 助手分析。AI 建议仅供参考，不要盲目执行刷机/清数据等高风险操作。

### 为什么 8.0.0.224 要改用 tmpfs + bind 合并？

原项目在 `8.0.0.221` 上验证有效的只读 `OverlayFS` 方案，在 `8.0.0.224` 上会导致重启服务时 `system_server` 卡死并触发整机重启。本分支改为：
1. 在独立的临时 `tmpfs` staging 目录内，将原 `/system/priv-app` 与 `/system/etc/permissions` 条目逐项 `bind`/`rbind` 合并，并加入 GSF / GMS / Play 商店与完整 `privapp` 权限 XML（避免 `/system` shared 挂载传播覆盖原目录）。
2. 通过 `mount -o rbind` 一次性提交合并树。
3. **仅重启 `system_server`**（不停止 `zygote`），等待系统重新扫描三件套为 `SYSTEM + PRIVILEGED`。
4. 全量使用系统身份（`su 1000`）查询 `pm` / `dumpsys` / `deviceidle`，规避 224 上 root shell 的 `Failed transaction (2147483646)`。

---

## 使用前准备

1. **临时 Root 工具（不打包在本项目中）**  
   请自行前往第三方项目获取临时 Root 与 KernelSU 授权：
   - 仓库主页：<https://github.com/MSEDGE-CORE/GhostLock-HonorFne>（GhostLock CVE-2026-43499 + KernelSU late-load）
   - **防踩坑提示**：原仓库 **Releases 里的 APK 不是 GhostLock 提权本体**（那是桌面动画模块），真正的手机端 APK 位于源码目录：
     - GhostLock 手机端 APK：[`tools/GhostLock-HonorFne-ThirdParty.apk`](https://github.com/MSEDGE-CORE/GhostLock-HonorFne/blob/main/tools/GhostLock-HonorFne-ThirdParty.apk)
     - 配套 KernelSU 管理器：[`deploy/KernelSU-manager.apk`](https://github.com/MSEDGE-CORE/GhostLock-HonorFne/blob/main/deploy/KernelSU-manager.apk)
   - 本仓库源码与自动构建流程**不包含** GhostLock 或 KernelSU 二进制，仅提供精确路径与文档指引。
2. **空间与内存要求**
   - 首次解压校验约需 **1.5 GB** 可用存储空间。
   - 点击恢复前需保证至少 **1 GB** 可用内存（`MemAvailable`）。
3. **下载安装本 App**
   - 前往本仓库 [Releases](https://github.com/NEK0NEO/honor60-gms-restore/releases) 下载 `Honor60GmsRestore-v1.2.1.apk` 并安装。
   - 本 App 使用独立包名 `io.github.nek0neo.honor60gms` 与独立工作目录 `/data/adb/honor60-gms-restore`，可与原版 `GoogleRestore` 共存而互不干扰。

---

## 使用步骤

1. **获取临时 Root**：使用 GhostLock 完成临时提权，并确保 KernelSU 管理器能正常弹出或授予 Root 权限。
2. **授予 Root 权限**：打开「荣耀60 谷歌服务恢复」，在 KernelSU 中允许本 App 获取 Root；点击「检查状态」确认设备识别和环境正常。
3. **一键恢复**：保存其他应用正在编辑的内容后，点击「一键恢复」并确认：
   - 首次运行会校验并解压内置组件到 `/data/adb/honor60-gms-restore/`（后续重启复用缓存，无需重复解压）。
   - 挂载提交后会重启 `system_server`（221 为 Overlay 重启 Android 服务），App 会短暂关闭或黑屏，属正常现象。
   - 等待约 **1–3 分钟**后重新打开本 App，点击「检查状态」确认三件套均为 `SYSTEM + PRIVILEGED`、谷歌联网策略允许且 HAware 防火墙已放行。
4. **验证登录与下载**：点击「打开 Play 商店」，登录 Google 账号并测试下载应用。
5. **整机重启后**：重复「步骤 1（GhostLock 重新临时 Root）→ 步骤 3（打开本 App 点一键恢复）」即可，无需重新登录或重新安装应用数据。

---

## 界面功能一览

- **一键恢复**：自动按固件分流（224 走 `tmpfs+bind`，221 走 `OverlayFS`）部署三件套并修复 HAware 联网策略；若三件套已是系统应用，则只修复联网配置不重启服务。
- **检查状态**：只读展示机型、固件适配层级、三件套 `SYSTEM/PRIVILEGED` 状态、挂载归属、系统网络策略与 HAware 防火墙状态。
- **仅修复联网与下载**：单独重新放行 GMS/Play 商店的 `netpolicy` 与荣耀 `haware_uid_black_list` 规则，并尝试添加电池优化白名单（受限时仅记警告不中断）。
- **打开 Play 商店**：快速唤起 Play 商店。
- **撤销本 App 的更改**：撤销本 App 施加的网络策略与自身挂载层，**不会删除 Google 账号、应用数据或缓存，也不会触碰外部/旧脚本创建的挂载**。
- **辅助与排障**：
  - **复制脱敏诊断日志**：一键复制不含邮箱/序列号的系统与状态诊断信息，方便提 Issue 或在酷安反馈。
  - **复制给 AI 的求助模板（含诊断日志）**：自动把诊断日志和待补全的背景问题放进剪贴板，补全后可交给任意 AI 助手分析。
  - **未实测设备使用须知 / 反馈模板**：内置未实测设备风险、失败后处理和规范反馈字段；完整版见 [docs/USAGE_NOTICE.md](docs/USAGE_NOTICE.md)。
  - **Play 商店应用设置**：直达系统设置中的 Play 商店详情页，方便清除数据或手动关闭电池优化。
  - **使用教程与 GhostLock 链接**：内置简明步骤与外链入口。

---

## 已知问题与排障提示

1. **`cmd deviceidle whitelist` 报错 / 后台保活**  
   在 `8.0.0.224` 上，通过 shell/binder 自动添加电池优化白名单可能受限。本版已将其降级为非致命警告，**不影响 Play 商店前台登录和下载**。如需后台推送/自动更新更稳定，请点击 App 内的「Play 商店应用设置」手动调整：
   - 设置 → 应用 → 应用启动管理 → Google Play 商店 → 关闭「自动管理」，打开允许自启动/后台活动；
   - 设置 → 电池 / 电池优化 → Google Play 商店 → 不允许优化。
2. **Play 商店点登录无反应**  
   先点本 App 的「检查状态」确认 GSF / GMS / Play 商店三者均为 `SYSTEM + PRIVILEGED` 且联网已放行；若仍无反应，点「Play 商店应用设置」→ 存储 → 清除数据，然后重新打开 Play 商店。
3. **8.0.0.224 开机期偶发系统 ANR**  
   在 224 固件整机重启初期曾观察到荣耀自身 `HnTimingTaskReceiver`（`TIME_SET` 广播）引起的偶发 `system_server` ANR（`/sys/fs/pstore` 无内核 panic），与本挂载方案本身无关；如重启后开机略慢请稍等系统完全进入桌面后再进行提权和恢复。
4. **Play Integrity / 设备认证**  
   恢复三件套仅保证基础 GMS 框架与 Play 商店登录下载可用，**不保证**通过 Play Integrity、CTS/设备认证或所有金融/游戏应用完整性检测；本工具不修改、不伪造任何完整性结果。
5. **未实测设备失败案例：荣耀50 NTH-AN00 8.0.0.224**
   2026-12-27 的反馈显示，荣耀50 走未实测 Bind 路径时 `system_server` 长时间未恢复，脚本日志中断并整机重启；重启后内存挂载消失，GSF 缺失，GMS/Play 商店仍是用户应用。工具没有写入系统分区，重启可清除临时状态，但这说明“能在 Android 14 上运行”不等于支持。请先阅读 [docs/USAGE_NOTICE.md](docs/USAGE_NOTICE.md)，按模板反馈或直接交给 AI 助手分析，不要反复重试。

---

## 从源码构建与 GitHub Actions

本源码仓库**不包含**任何 Google APK / `.so` 文件及正式签名私钥。

### 内置组件测试清单（与上游 `v1.1.0` 一致）

校验清单见 [config/expected-payload.sha256](config/expected-payload.sha256)，共 62 个文件：

| 组件 | 版本 |
| --- | --- |
| Google Services Framework | `14-13361510` |
| Google Play services | `26.40.32` (`190400-995630914`, `arm64`) |
| Google Play Store | `53.5.48-24`（拆分安装包） |

### Linux / ARM64 本机构建（无需 Gradle）

需要 JDK 17、`python3`、`aapt`、`zipalign`、`android-35`（或 `34`）的 `android.jar` 以及 `d8.jar` / `apksigner.jar`：

```bash
# 方式 A：从已验证的 Release APK 提取并校验 payload
./build.sh --from-apk /path/to/GoogleRestore.apk

# 方式 B：用本地原始 Google 安装包组装并校验 payload 后构建
python3 prepare-payload.py --gsf /path/to/gsf.apk --gms /path/to/gms.apk --store /path/to/store.apkm
./build.sh
```

Windows PowerShell 可使用 `.\build.ps1`。输出位于 `out/Honor60GmsRestore-v1.2.1.apk` 及 `.sha256`。

### GitHub Actions 自动签名与发版

工作流定义在 [.github/workflows/build.yml](.github/workflows/build.yml)：
- 普通 `push` / `pull_request`：未配置 Secrets 时自动使用临时调试签名完成 CI 构建与单测验证；
- 打 `v*` 标签发布 Release：强制校验正式签名 Secrets，自动拉取并逐文件 SHA-256 校验 payload，输出正式签名 APK 与校验和并发布到 GitHub Releases。
- 详细 Secrets 配置方法见 [docs/SIGNING_AND_ACTIONS.md](docs/SIGNING_AND_ACTIONS.md)。

---

## 致谢与版权声明

- 本项目基于 [smr518/google-services-restore](https://github.com/smr518/google-services-restore)（Apache-2.0）进行改造开发，在此向原作者 `smr518` 致谢。
- 本仓库自行编写的 App、Helper、Shell 脚本、构建脚本和权限配置采用 **Apache License 2.0** 开源（详见 [LICENSE](LICENSE) 与 [NOTICE](NOTICE)）。
- **Google Play services、Google Services Framework、Google Play Store 为 Google LLC 的专有软件**，不属于 Apache-2.0 开源代码；Release APK 中打包这些组件仅供个人研究与设备恢复便利，如涉及权利人主张或平台规范可能随时下架。
- 本项目与 Google、HONOR（荣耀）无任何官方关联或背书。

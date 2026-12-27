# Honor 60 GMS Restore v1.2.1

v1.2.0 的小版本更新：保留未实测设备的“尝鲜”能力，但补上了明确的使用须知、规范反馈和 AI 求助入口；诊断信息也更容易判断“是否是 system_server 重启中断”。

## 主要更新

- **保留未实测设备尝鲜，但新增强制须知**
  - App 新增「未实测设备使用须知 / 反馈模板」入口，并在未实测设备的一键恢复确认流程中明确提示。
  - 须知包含：尝试前备份、失败后不要反复重试、先强制重启再取诊断日志，以及规范反馈必须提供的信息。
  - 新增「复制给 AI 的求助模板（含诊断日志）」：自动把诊断日志和需要补全的背景问题放入剪贴板，可直接交给任意 AI 助手分析。
- **诊断增强**
  - 脱敏诊断报告新增 `boot_id`、`uptime_sec`、`boot_completed`、`bootreason`、`system_server` 当前值。
  - 增加上次恢复会话状态：`session_state` / `last_attempt_interrupted_by_reboot`，可区分“成功完成”“当前 boot 未结束”和“被整机重启中断”。
  - `检查状态` 若检测到上次恢复会话被重启中断，会明确提示“上次记录可能不是当前状态”。
  - 若检测到用户版（非 SYSTEM）GSF/GMS/Play 商店，状态和恢复日志会给出提示，建议先记录或清理其他安装器/改包残留。
- **文档与发布**
  - 新增 [`docs/USAGE_NOTICE.md`](docs/USAGE_NOTICE.md)：未实测设备使用须知、规范反馈模板、直接求助 AI 的说明。
  - README、酷安发布稿同步更新；明确已知的荣耀50 `NTH-AN00 / 8.0.0.224` 失败反馈，并说明荣耀50 不在支持范围。

## 支持范围（不变）

| 设备 | 版本 | 状态 |
| --- | --- | --- |
| 荣耀 60 `LSA-AN00` | `8.0.0.224` | 本分支真机实测通过（tmpfs+bind） |
| 荣耀 60 `LSA-AN00` | `8.0.0.221` | 沿用上游 v1.0.x 实测（OverlayFS），本分支未在 221 复测 |
| 其他 Android 14+ / arm64 设备 | — | 未实测，可自行尝鲜，不保证成功 |

**已知失败案例**：荣耀50 `NTH-AN00 / 8.0.0.224(C00E222R5P6)` 走未实测 Bind 路径时，`system_server` 40 秒内未重新出现，脚本日志中断并整机重启；重启后内存挂载消失，GSF 缺失，GMS/Play 商店仍是用户应用，恢复未完成。工具没有写系统分区；若遇到类似情况，请先强制重启，再按使用须知获取脱敏诊断日志并反馈，或直接交给 AI 助手分析。不要在该机型上反复重试。

## 下载与校验

- 附件 `Honor60GmsRestore-v1.2.1.apk`（含已校验的 Google 三件套组件），可核对同目录 `.sha256` 文件。
- 本 APK 不包含 GhostLock / KernelSU 临时 Root 工具；请自行通过 [GhostLock-HonorFne](https://github.com/MSEDGE-CORE/GhostLock-HonorFne) 获取临时 Root。注意原仓库 Releases 里的 APK 不是 GhostLock 本体，手机端 APK 位于源码目录 [`tools/GhostLock-HonorFne-ThirdParty.apk`](https://github.com/MSEDGE-CORE/GhostLock-HonorFne/blob/main/tools/GhostLock-HonorFne-ThirdParty.apk)。
- 首次运行需要约 1.5 GB 可用存储；整机重启后临时 Root 与内存挂载都会消失，重新提权后点「一键恢复」即可。

## 版权声明

源码部分采用 Apache-2.0（详见 `LICENSE` 与 `NOTICE`）；Release APK 内打包的 Google 三件套版权归 Google LLC 所有。本项目与 Google、HONOR 无官方关联或背书。

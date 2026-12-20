# Honor 60 GMS Restore v1.2.0

基于 `smr518/google-services-restore` (v1.1.0, Apache-2.0) 改造，新增 **HONOR 60（LSA-AN00）MagicOS 8.0.0.224** 真机实测通过的 `tmpfs + bind` 合并挂载方案，并保持对 `8.0.0.221` 上游实测路径的自动兼容。

## 本版主要更新

- **新增 8.0.0.224 实测方案（tmpfs + bind 合并 + 仅重启 `system_server`）**：
  - 彻底避开 `8.0.0.224` 上 OverlayFS 导致 `system_server` 卡死重启的问题；
  - 独立 `tmpfs` staging 逐项 bind 合并后 `mount -o rbind` 原子提交，不停止 `zygote`；
  - 实测在 `LSA-AN00 8.0.0.224(C00E222R8P3)` 上完成「整机重启 → GhostLock 临时 Root → 本 App 一键恢复 → 三件套 SYSTEM + PRIVILEGED → HAware 放行与商店电池白名单」完整闭环；若恢复稳定后荣耀系统再次限制 GMS 联网，点一次「仅修复联网与下载」即可。
- **按固件版本自动分流**：
  - `LSA-AN00 8.0.0.221` 自动沿用上游已实测的 `OverlayFS` 路径（注：本分支未在 221 真机复测）；
  - `LSA-AN00 8.0.0.224` 及其他符合 `SDK34+` / `arm64-v8a` 条件的设备使用 `tmpfs + bind` 合并路径（未实测机型需经过高危二次确认）。
- **修复 224 权限与联网配置问题**：
  - `pm` / `dumpsys package` / `cmd deviceidle` 全量通过 `su 1000` 执行，避免 root shell 报 `Failed transaction (2147483646)`；
  - `deviceidle` 电池白名单失败降级为提示性警告，不再中断「仅修复联网与下载」。
- **独立标识与实用辅助功能**：
  - 独立包名 `io.github.nek0neo.honor60gms` 与独立工作目录 `/data/adb/honor60-gms-restore`，可与原版共存；
  - 新增「复制脱敏诊断日志」「Play 商店应用设置（清数据/电池优化）」「使用教程与 GhostLock 链接」入口。

## 下载与校验

- 下载附件中的 `Honor60GmsRestore-v1.2.0.apk`（含已校验的 Google 三件套组件），可核对同目录 `.sha256` 文件。
- 本 APK **不包含** GhostLock / KernelSU 临时 Root 工具；请先通过 [GhostLock-HonorFne](https://github.com/MSEDGE-CORE/GhostLock-HonorFne) 获取临时 Root 后再使用。
  - **注意**：`GhostLock-HonorFne` 原仓库 Releases 里的 APK 并非 GhostLock 本体，手机端 APK 藏在源码目录 [`tools/GhostLock-HonorFne-ThirdParty.apk`](https://github.com/MSEDGE-CORE/GhostLock-HonorFne/blob/main/tools/GhostLock-HonorFne-ThirdParty.apk)（配套管理器在 [`deploy/KernelSU-manager.apk`](https://github.com/MSEDGE-CORE/GhostLock-HonorFne/blob/main/deploy/KernelSU-manager.apk)）。
- 整机重启后临时 Root 与内存挂载均会失效，重启后重新提权并点「一键恢复」即可。

## 版权声明

源码部分采用 Apache-2.0（详见仓库 `LICENSE` 与 `NOTICE`）；Release APK 内打包的 Google 三件套版权归 Google LLC 所有，不因打包而转为开源软件。本项目与 Google 及 HONOR 无官方关联。

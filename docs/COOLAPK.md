# 酷安发布文案草稿（荣耀60 谷歌服务恢复 v1.2.0）

> 标题建议：`荣耀60 (8.0.0.224/221) 临时Root一键恢复谷歌三件套管理器 v1.2.0（开源/不碰OverlayFS）`

---

### 正文文案

给还在用 **荣耀60（LSA-AN00）MagicOS 8.0.0.224** 的机友分享一个开箱即用的谷歌服务恢复管理器 App！

之前很多机友反馈原版 `GoogleRestore` 在 **8.0.0.221** 能用，但升级到 **8.0.0.224** 后一点一键恢复就会卡死然后整机重启（踩坑定位是 224 下 OverlayFS + 重启服务触发的）。这个版本基于大佬 `smr518/google-services-restore`（Apache-2.0）源码改造，已在我自己的荣耀60 8.0.0.224 上跑通三件套系统化 + Play 商店正常登录！

#### 适配与实测情况（诚实说明）
- **荣耀60 `LSA-AN00` 8.0.0.224**：**已真机实测通过**（改用 `tmpfs + bind` 合并挂载 + 只重启 `system_server`，不碰 OverlayFS、不杀 zygote，GSF/GMS/Play 商店全为 SYSTEM + PRIVILEGED，可正常登录下载）。
- **荣耀60 `LSA-AN00` 8.0.0.221**：脚本里自动分流沿用了原项目已实测的 OverlayFS 方案（**说明**：我手上机子是 224，这个新打包版本没在 221 真机复测，如有 221 机友测试欢迎评论区反馈）。
- **其他 Android 14 arm64 荣耀机型（如 60 Pro / 70）**：未实测，App 内做了高危二次确认，想尝鲜的机友请谨慎并确保重启可恢复。

#### 核心改进
1. **224 专属稳定方案**：`tmpfs + bind` 逐项合并后 `rbind` 提交，只重启 `system_server`，不写系统分区、不关 SELinux。
2. **修复 224 联网修复报错**：所有包查询改走 `su 1000`，解决 224 上 `deviceidle` 报错导致“仅修复联网与下载”中断的问题。
3. **独立包名 & 目录**：可与原版共存；撤销功能只撤本 App 自己的挂载和规则，不删账号和应用数据。
4. **实用小工具**：自带「一键复制脱敏诊断日志」「Play 商店系统设置直达（方便清数据/关电池优化）」「教程与 GhostLock 链接」。

#### 使用前必看（重要！）
1. **本 App 不带任何提权/漏洞工具！** 仅用于获取临时 Root 后的谷歌三件套恢复。临时 Root 请前往 GitHub：`MSEDGE-CORE/GhostLock-HonorFne`（GhostLock + KernelSU）。
   - **防踩坑**：原项目 Releases 里的 APK 不是 GhostLock 本体！真正的 APK 藏在源码目录 `tools/GhostLock-HonorFne-ThirdParty.apk`（配套 KernelSU 管理器在 `deploy/KernelSU-manager.apk`）。
2. **不是永久生效！** 临时 Root 整机重启后会失效，重启后重新跑一遍 GhostLock 提权，再打开本 App 点一下「一键恢复」即可（数据、登录态都在，不用重新折腾）。
3. 首次准备约需 1.5GB 剩余存储、恢复时需至少 1GB 可用内存；点击恢复后 App 短暂关闭/黑屏 1–3 分钟属正常现象。
4. 不保证通过 Play Integrity / 强风控金融软件或海外游戏反作弊检测，也不做任何伪造。

#### 下载与开源地址
- **GitHub 开源仓库 & Release 下载**：`https://github.com/NEK0NEO/honor60-gms-restore`
- （如需国内网盘分流，可在此处补充网盘链接与 APK SHA-256 校验值）

#### 致谢与版权声明
- 代码基于 `smr518/google-services-restore`（Apache-2.0）二次开发，完整保留 `LICENSE` 与 `NOTICE`。
- Release 安装包内打包的 Google Play 服务 / GSF / Play 商店版权归 Google LLC 所有，仅供个人研究与设备恢复便利，不保证长期提供下载。
- 欢迎各位 224 / 221 机友测试反馈，遇到问题直接点 App 里的「复制脱敏诊断日志」发评论区或提 GitHub Issue！

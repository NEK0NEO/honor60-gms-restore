# 签名 Key 备份与 GitHub Actions Secrets 配置指南

为避免私钥泄露，正式签名 keystore（`.signing/honor60-gms-restore.jks`）与密码文件（`.signing/password.txt`）均已加入 `.gitignore`，**绝不提交到 Git 仓库**。

## 1. 妥善备份本机生成的签名文件

首次在本机运行 `./build.sh` 后，会在仓库目录下生成：
- `.signing/honor60-gms-restore.jks`（签名私钥库，alias 为 `release`）
- `.signing/password.txt`（高强度随机密码）

**请将 `.signing/` 整个目录备份到你自己的安全位置（如加密网盘 / 密码管理器）**。后续发布 v1.2.1、v1.3.0 等版本时必须使用同一份 keystore，酷安和 GitHub 用户才能直接覆盖升级。

## 2. 将签名配置到 GitHub Actions Secrets

进入 GitHub 仓库页面：**Settings → Secrets and variables → Actions → New repository secret**，添加以下 3 个 Secret（可选第 4 个）：

| Secret 名称 | 值来源 |
| --- | --- |
| `SIGNING_KEYSTORE_BASE64` | 运行 `base64 -w 0 .signing/honor60-gms-restore.jks` 得到的整行字符串 |
| `SIGNING_STORE_PASSWORD` | `.signing/password.txt` 的完整内容（无换行） |
| `SIGNING_KEY_ALIAS` | `release` |
| `SIGNING_KEY_PASSWORD` | （可选）与 `SIGNING_STORE_PASSWORD` 相同，不填时工作流自动复用 store 密码 |
| `PAYLOAD_APK_URL` | （可选）如上游 v1.1.0 Release 链接失效，可在此覆盖为你自托管的已校验 APK 下载地址 |

如果你安装了 GitHub CLI (`gh`)，也可以在仓库目录一键导入：

```bash
base64 -w 0 .signing/honor60-gms-restore.jks | gh secret set SIGNING_KEYSTORE_BASE64
gh secret set SIGNING_STORE_PASSWORD < .signing/password.txt
printf 'release' | gh secret set SIGNING_KEY_ALIAS
```

## 3. 触发自动构建与发布

- **普通 push / PR**：即使未配置 Secrets，Actions 也会自动跑单测并以临时调试签名构建 CI 验证包（上传为 Workflow Artifact）。
- **正式发布 Release**：配置完 Secrets 后推送版本标签即可自动构建正式签名 APK 并创建 GitHub Release：

```bash
git tag v1.2.0
git push origin main --tags
```

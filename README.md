# AuraBooks (iOS Liquid Glass 电子书检索与书架)

AuraBooks 是一款极简液态玻璃（Liquid Glass）风格的原生 SwiftUI iOS 应用，集成了开放电子书检索、OPDS 书库订阅、自定义 `{q}` 网页检索直达（支持自动拦截电子书下载），以及基于 **Core Haptics** 引擎的精密震动反馈。

## 核心特性

- **极简液态玻璃视觉**：GPU 缓存环境光晕 + 多重镜面折射玻璃边框（自动适配 iOS 26 原生 `.glassEffect` 与 iOS 16+ 材质回退），内置 4 套主题光晕（冰川青 / 极光紫 / 曜石银 / 香槟金）。
- **Core Haptics 精密触感**：内置 7 套独立瞬态/和弦震动波形（清脆玻璃、微距轻触、胶囊切换、检索脉冲、入库启程、完成和弦、异常警示），支持全局强度调节与试振。
- **内置开放书源**：
  - Project Gutenberg（Gutendex API）
  - Open Library + Internet Archive 公开直链
  - Standard Ebooks & 自定义 OPDS 书库（支持 Calibre-Web / Kavita 等）
- **自定义网页搜索项 (`{q}` 模板) + 下载拦截**：
  - 支持在「探索」页或「书源」页随时新增任意含 `{q}` 占位符的网页检索地址（例如 `https://example.com/search?q={q}`）。
  - 点击即在内置液态玻璃浏览器中打开，支持一键在多个网页源间切换同一关键词。
  - 当页面触发 `.epub` / `.pdf` / `.mobi` / `.azw3` / `.cbz` / `.fb2` 等电子书下载时，自动拦截并保存至「我的书架」，并可一键发送到苹果「图书（Apple Books）」。

---

## GitHub 云端自动打包 `.ipa`

本项目已内置 `.github/workflows/build-ipa.yml`，可在 GitHub Actions `macos-latest` 环境中免开发者证书编译未签名 `.ipa`：

1. 在 GitHub 上新建一个仓库（公开或私有均可）。
2. 在本地 `AuraBooks` 目录执行：
   ```bash
   git add .
   git commit -m "Initial AuraBooks iOS project"
   git branch -M main
   git remote add origin https://github.com/<你的用户名>/<仓库名>.git
   git push -u origin main
   ```
3. 打开 GitHub 仓库的 **Actions** 标签页，等待 `Build Unsigned iOS IPA` 运行完成（约 2～3 分钟）。
4. 在本次运行详情页底部的 **Artifacts** 中下载 `AuraBooks-unsigned-ipa`，解压即可得到 `AuraBooks-unsigned.ipa`。
5. 若推送 `v1.0.0` 等 `v*` 标签，Workflow 还会自动创建 GitHub Release 并附带 `.ipa` 文件。

## 安装到 iPhone / iPad

未签名的 `.ipa` 可通过以下常用自签 / 侧载工具安装到 iOS 16.0+ 设备：
- **AltStore / SideStore**（免费 Apple ID 即可，支持定期自动续签）
- **Sideloadly**（Windows / macOS 桌面直接注入签名安装）
- **TrollStore**（若设备系统版本支持巨魔，可直接永久安装免重签）

<p align="center">
  <img src="docs/images/logo.png" width="88" alt="大备读书">
</p>

<h1 align="center">大备读书</h1>

<p align="center">
  本地优先的手机电子书阅读器：书只在你的手机上，不上传，也不帮你去别的网站找书。
</p>

<p align="center">
  <a href="README.en.md">English</a> ·
  <a href="https://dabeidushu.com">官网下载</a> ·
  <a href="PRIVACY.md">隐私说明</a> ·
  <a href="docs/building.md">从源码编译</a>
</p>

> **测试版 v0.9.0**：主要功能都已完成，还在打磨。安卓可用；iOS 版功能基本齐全，还没上架，可以从源码编译装到自己的 iPhone 上试用。欢迎试用和[反馈问题](https://github.com/chunlHU/DABEI/issues)。

| 书架 | 阅读（夜晚） | 笔记 | 笔记详情 | 阅读统计（夜晚） |
|---|---|---|---|---|
| <img src="docs/screenshots/shelf.png" width="160"> | <img src="docs/screenshots/reader-dark.png" width="160"> | <img src="docs/screenshots/notes.png" width="160"> | <img src="docs/screenshots/note-detail.png" width="160"> | <img src="docs/screenshots/stats-dark.png" width="160"> |

<sub>截图里的书名、作者和文字都是虚构的测试内容。</sub>

## 能做什么

- **大文件秒开**：几百 MB 的 TXT 直接打开，第一次打开约 0.7 秒就看到正文，目录在后台生成（200 MB、5 万多章约 2 秒）。
- **认得准**：自动识别 GBK / GB18030 / Big5 / UTF-8 编码；智能分章（"第一章""卷一""Chapter 1"……），没有章节标题的书按字数切成小节；按固定宽度硬换行的文本会自动接回段落。
- **中文排版**：TXT 和 EPUB 用同一套排版——统一行高、标点挤压、两端对齐、首行缩进、中西文间距；中文、英文字体分开选，英文字号可以单独微调；字号、字体、字重、行距、段距、页边距都能调；纯色和纸纹背景；翻页跟手。可以竖排（从上往下、从右往左，汉字立着、英文数字躺着，划线、笔记、听书高亮都照常），阅读方向可以选从左往右或从右往左。
- **自动阅读**：上下慢慢滚动（正在读的那段亮着），或者到时间从右上角折页翻过去，速度可调。
- **多种格式**：TXT、EPUB、MOBI / AZW3（导入时转成 EPUB，排版和笔记都能用）、PDF（看原样页面，左右翻或上下连续滚，双指放大跟手；框选摘录成图片笔记、一键提取或 AI 誊写原文，涂鸦笔、橡皮；平板上旁边的笔记栏可以换成手写白板或按目录排的大纲；论文可以记文献信息，导出到 Obsidian 带引用键）。
- **净化**：自动认出夹在正文里的广告、网址和反复出现的推广语，隐藏起来；随时能看原文、标"这不是广告"，也能自己加规则。
- **听书**：用手机系统的朗读引擎，朗读前先把数字、符号整理成好听的中文；当前句高亮、自动翻页、锁屏和耳机控制、定时停止。
- **随笔记**：选中文字记文字或语音笔记；划线、波浪线、高亮；类别、颜色；笔记之间可以互相关联（双链）；导出成 Obsidian 能直接打开的 Markdown 文件夹，或者做成卡片图片（也可以让你自己设置的 AI 视觉模型把照片画成插画做卡片）。
- **书架**：标签、书单（还有一个要密码才能打开的隐藏书单，里面的书和笔记不在书架和笔记页出现）、筛选、本次在读（书脊或卡片堆叠）、阅读统计、读完的纸质书记录；书架语录（背景可以放几张自己的照片轮流显示，也可以只放照片不显示那句话）。
- **导入**：从手机里选文件（zip 压缩包里的书一次全部导入）；电脑浏览器通过 Wi-Fi 把书拖到手机；扫描文件夹或整个手机存储（下载、微信、QQ），按格式分好类勾选导入。
- **书库**：大备读书自己排版的公版书，一键加入书架；第一本是《论语》，篇名、说话人都有讲究。更多的书（包括英文原版）放在官网上，在书库里点“下载”，核对过校验值再放进书架。
- **AI 问答（可选）**：填上你自己的 AI 服务（DeepSeek、通义千问、Kimi 等）后，读书时问情节、人物、脉络（只用你已经读过的部分，不剧透），或者问书架、书单、笔记和阅读记录。
- **界面**：白天 / 夜晚 / 跟随系统；简体中文、繁體中文、English；平板上自动换成左右两栏（侧栏可以收起、自选显示的内容），AI 对话框停在侧边，横屏读书一屏两页。
- **多端同步（可选）**：用你自己的坚果云、NAS（WebDAV）或 S3 兼容存储在几台手机之间同步书架、进度和笔记，不经过我们的服务器；书籍文件可选择只在 Wi-Fi 下同步。
- **数据在你手里**：一键备份全部数据，一键恢复；备份里的笔记就是 Markdown 文件，没有这个 App 也能打开。

## 隐私

- 不用注册，没有广告，没有统计、推送或其他第三方数据 SDK，不读取设备标识。
- 书的文件不会上传到我们这里；正文只在你使用 AI 问答提问时，把已读部分的相关片段发给你自己设置的 AI 服务商；打开多端同步的"同步书籍文件"时，书籍文件存进你自己的网盘。
- 联网只有这几种：打开 App 时读取官网上的版本号看有没有新版本（可以关掉）；你主动下载正文字体时；你开启并使用 AI 问答、AI 重画照片时（只连你填写的服务商）；Wi-Fi 传书页打开时在局域网里开一个上传网页；你开启多端同步时（只连你填写的网盘）。前两种不发送任何个人信息。
- 不提供在线书源、书城或网页抓取，只读你自己导入的书。

详见 [PRIVACY.md](PRIVACY.md)。

## 下载和安装

测试版安装包（安卓 APK）在官网 [dabeidushu.com](https://dabeidushu.com) 下载，同时发布在 [Releases](https://github.com/chunlHU/DABEI/releases)，每个版本都附校验值。
装好以后，有新版本时 App 会提示（可以在"我的 → 版本"里关掉）；直接覆盖安装，数据不会丢，**不要先卸载**。

- 安卓 7.0 及以上可以安装；导出笔记、备份数据需要安卓 10 及以上。
- iOS 版还没上架，可以按 [docs/building.md](docs/building.md) 从源码编译装到自己的 iPhone 上（需要 Mac）。iOS 上没有扫描导入和音量键翻页（系统不允许）。

## 从源码编译

需要 Flutter 3.50（stable）。

```bash
flutter pub get
flutter test
flutter run
```

完整说明（安卓打包、签名、iOS、各种生成脚本）见 [docs/building.md](docs/building.md)；代码结构和关键设计见 [docs/architecture.md](docs/architecture.md)。

## 参与

- 发现问题、想要新功能：请提 [Issue](https://github.com/chunlHU/DABEI/issues)。**不要上传受版权保护的书籍文件**，描述现象或用自己做的小样本即可。
- 提交代码：请先看 [CONTRIBUTING.md](CONTRIBUTING.md)。
- 安全问题请不要公开提 Issue，见 [SECURITY.md](SECURITY.md)。
- 社区准则：[CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md)。
- 每个版本改了什么：[CHANGELOG.md](CHANGELOG.md)。

## 许可证

代码使用 [Apache License 2.0](LICENSE)。用到的第三方组件和它们的许可证见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

"大备读书"这个名字和图标不在许可证授权范围内：你可以修改代码、自己发布，但请换一个名字和图标，见 [TRADEMARK.md](TRADEMARK.md)。

Copyright 2026 chunlHU

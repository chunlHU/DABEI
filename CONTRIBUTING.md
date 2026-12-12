# 参与大备读书

谢谢你愿意帮忙！提问题、提建议、改文档、提交代码都欢迎。

## 提问题（Issue）

- **请不要上传受版权保护的书籍文件**，也不要贴大段书的原文。描述现象就好；需要样本时，用自己写的小文件，
  或者用 `tools/gen_test_books.py` 生成的测试书（全是随机拼出来的文字）。
- 写清楚：手机型号和系统版本、App 版本（我的 → 版本）、书的格式和大概大小、怎么操作出现的问题、你期望的结果。截图很有帮助。
- 先搜一下已有的 Issue，看看是不是已经有人提过。

## 不会做的功能

这些不会合并，请不要为它们提交代码：

- 在线书源、书城、网页抓取、从第三方网站下载书籍（有版权风险）。书库只放大备读书自己排版的公版书，从官网下载。
- 上传书的文件或正文到任何服务器。
- 统计、广告、推送等会采集数据的第三方 SDK。

## 提交代码（Pull Request）

1. Fork 仓库，从 `main` 拉一个新分支。
2. 改动尽量小而集中：一个 PR 做一件事。大的改动请先开 Issue 讨论。
3. 提交前在本地跑通：

   ```bash
   flutter analyze        # 要求零问题
   flutter test
   ```

4. 改了核心逻辑（编码识别、分章、净化、阅读位置、笔记、备份恢复等），请补上单元测试。
5. 改了界面，请在 PR 里附截图。

### 代码约定

- Flutter（stable）+ Dart 3；状态管理用 Riverpod，路由用 go_router，本地数据库用 drift。
- 界面文案不要直接写在代码里：加到 `lib/app/strings_zh_hans.dart`（简体，源头）和 `lib/app/strings_en.dart`（英文），
  然后运行 `python3 tools/gen_strings.py` 生成门面 `strings.dart` 和繁体，代码里用 `S.xxx`。
- 代码注释可以写中文。
- 和安卓 / iOS 原生代码打交道的部分放在 `lib/platform/`，原生代码在 `android/` 和 `ios/`。
- 改了数据库的表要写迁移，旧数据不能丢。

### 新增依赖

- 只接受 MIT、BSD、Apache-2.0 等宽松许可证的依赖，**不接受 GPL / AGPL / LGPL**。
- 加依赖前运行 `python3 tools/check_licenses.py` 检查（包括间接依赖），并在 PR 里说明为什么需要它。
- 新的联网请求需要在 PR 里说明用途，并更新 [PRIVACY.md](PRIVACY.md)。

## 许可证

提交到本仓库的贡献，按 [Apache License 2.0](LICENSE) 第 5 条，以同样的许可证授权。请只提交你有权提交的代码。

## 行为准则

参与本项目请遵守 [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md)。

---

**English.** Contributions are welcome. Please never upload copyrighted books in issues. Before a PR, run `flutter analyze` (zero issues) and `flutter test`; add tests for core logic and screenshots for UI changes. UI strings live in `lib/app/strings_zh_hans.dart` and `lib/app/strings_en.dart` (then run `python3 tools/gen_strings.py`). Only permissive dependencies (MIT / BSD / Apache-2.0) are accepted; no GPL family, no online book sources, no data-collecting SDKs. Contributions are licensed under Apache-2.0 (section 5).

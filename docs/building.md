# 从源码编译

## 准备

| 需要 | 版本 | 说明 |
|---|---|---|
| Flutter | 3.50（stable 频道） | 自带 Dart 3.14；`flutter doctor` 检查环境 |
| 安卓 | Android Studio（或命令行 SDK）、JDK 17 | 编译安卓版 |
| iOS | macOS + Xcode | 编译 iOS 版（iOS 15 及以上） |
| Python 3 | 3.9 及以上 | 只有运行 `tools/` 里的生成和检查脚本时需要 |

```bash
git clone https://github.com/chunlHU/DABEI.git
cd DABEI
flutter pub get
```

## 检查和测试

```bash
flutter analyze             # 静态检查，要求零问题
flutter test --timeout 120s # 全部单元测试和界面测试
```

每次推送和 Pull Request，GitHub Actions 会自动跑这两项和依赖许可证检查（`.github/workflows/ci.yml`）。

## 安卓

在手机上调试运行（手机打开"开发者选项 → USB 调试"并连上电脑）：

```bash
flutter run
```

打安装包：

```bash
flutter build apk --release
```

安装包在 `build/app/outputs/flutter-apk/app-release.apk`。

**更新已经装着的 App 时不丢数据**：`flutter run`、`flutter install` 在覆盖安装失败时会先卸载旧版（书架、笔记会被清空）。
想保留数据，用这个脚本，它只做覆盖安装，失败就停下，绝不卸载：

```bash
bash tools/install_android.sh
```

### 正式签名

没有签名配置时，release 包用的是本机的调试签名，只适合自己装着用。发布给别人的安装包要用你自己的签名。

最简单的办法：运行

```bash
bash tools/build_release_apk.sh
```

第一次运行会带你生成签名文件（放在 `~/dabeidushu-signing/`）并写好 `android/key.properties`，然后打出正式签名的安装包，
连同 SHA-256 校验值和一份给测试者看的安装说明放进 `build/release/`。以后每次发版都运行它即可。

也可以手动配置：

1. 生成签名文件（只做一次，**妥善备份，丢了以后就没法给老用户发更新**）：

   ```bash
   keytool -genkey -v -keystore ~/dabei-release.jks -keyalg RSA -keysize 2048 -validity 10000 -alias dabei
   ```

2. 新建 `android/key.properties`（已在 `.gitignore` 里，不会被提交）：

   ```properties
   storeFile=/绝对路径/dabei-release.jks
   storePassword=你的密码
   keyAlias=dabei
   keyPassword=你的密码
   ```

3. 再运行 `flutter build apk --release`，就会用这个签名。

注意：调试签名的包和正式签名的包不能互相覆盖安装。手机上装着调试签名版本时，先在"我的 → 数据与存储"里备份，
卸载后装正式版，再从备份恢复。

## 发布新版本（安卓）

已经装了 App 的人靠官网的 `version.json` 收到更新提示。发版就是：版本号改大 → 打正式签名的包 → 先传安装包、最后传 `version.json`。

### 平时：GitHub Actions 自动发版

1. 新建分支，改版本号：`pubspec.yaml` 的 `version`（比如 `0.9.1+901`）和 `lib/app/app_info.dart` 的 `appVersion`、`appBuild` 一起改；
   **构建号（`+` 后面的数）必须比上一版大**（`flutter test` 会核对这两处一致）。
   在 `tools/release_notes.txt` 写这一版的更新说明（一行一条，会显示在 App 的更新提示里），`CHANGELOG.md` 也记一笔。
2. 提 Pull Request，CI 通过后合并到 main。
3. 在 main 的最新提交上打标签并推送：

   ```bash
   git checkout main && git pull && git tag v0.9.1 && git push origin v0.9.1
   ```

4. `.github/workflows/release.yml` 会自动：
   - 核对标签和 `pubspec.yaml` 的版本一致、标签在 main 上、构建号比官网上现在的大；
   - 跑全部测试，打正式签名的安装包；
   - 核对新安装包的签名和官网上现有版本的**完全一样**（不一样就停下：签名不同的包老用户装不上）；
   - 发布到 GitHub Releases（附校验值）；
   - 把安装包传到官网的 `/downloads/`，**最后**再传 `version.json`。

需要在仓库 Settings → Secrets and variables → Actions 里配置（`release.yml` 开头有说明）：

| Secret | 内容 |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | 签名文件的 base64（macOS：`base64 -i 签名文件.jks \| pbcopy`） |
| `ANDROID_KEYSTORE_PASSWORD`、`ANDROID_KEY_ALIAS`、`ANDROID_KEY_PASSWORD` | 签名文件密码、钥匙别名、钥匙密码 |
| `DEPLOY_HOST`、`DEPLOY_USER` | 官网服务器的 IP 和登录用户名 |
| `DEPLOY_SSH_KEY` | **发版专用**的部署钥匙：在服务器上限制成只能往发版文件夹里添加文件（rrsync），不能登录 |
| `DEPLOY_KNOWN_HOSTS` | 服务器的主机公钥（known_hosts 格式），连接时严格核对，不临时抓取 |

签名文件只能有一个，**丢了就没法再给已安装的用户发更新**；放进 GitHub Secrets 前，确认本地另有备份。
外部贡献者的 Pull Request 拿不到这些 Secrets，只有维护者推送的标签才会触发发版。

### 备用：在自己电脑上打包

```bash
bash tools/build_release_apk.sh
```

`build/release/` 里会有安装包、校验值和 `version.json`（`tools/write_version_json.sh` 生成）。
上传时先传安装包，**最后**再传 `version.json`；顺序反了的话，用户可能收到更新提示却下载不到安装包。

### 只改了 iOS 的版本

版本号照样改大（安卓和 iOS 共用一个版本号，iOS 的版本和构建号也取自 `pubspec.yaml`），
但 `tools/release_notes.txt` 不改：它会显示在安卓用户的更新提示里。改动写进 `CHANGELOG.md` 这一版的"iOS"一节，
这一版不打标签，安卓用户也就不会收到没有变化的更新。下一个有安卓改动的版本照常写更新说明、发版。

## iOS

iOS 版功能基本和安卓一样，几处不同：没有扫描导入（App 看不到别的 App 的文件）和音量键翻页（系统不允许）；
没有"下载"文件夹，导出笔记和完整备份直接弹系统分享面板，由用户选"存储到文件"等，笔记卡片存进相册；
翻译用系统自带的翻译面板（iOS 17.4 起）；不在 App 里检查更新。

需要一台 Apple 芯片的 Mac，Xcode 要支持手机上的 iOS 版本（比如 iOS 27.2 要 Xcode 27.2，它要求 macOS 26.6 及以上）。
插件大多由 Swift Package Manager 管理；听书用的 `flutter_tts` 还不支持它，要用 CocoaPods，
所以 Mac 上要装 CocoaPods（`brew install cocoapods`）。`pod install` 由 Flutter 自动运行，不用手动。

### 第一次准备：Mac

1. 从 App Store 装 Xcode，打开一次让它装好组件，再运行：

   ```bash
   sudo xcode-select -s /Applications/Xcode.app
   ```

   ```bash
   sudo xcodebuild -runFirstLaunch
   ```

2. Xcode → Settings → Apple Accounts（旧版 Xcode 叫 Accounts），登录 Apple ID（免费的也可以，限制见下面）。
   开发证书和描述文件不用手动生成，第一次运行 `tools/install_ios.sh` 时 Xcode 会自动生成。
3. 装 CocoaPods：`brew install cocoapods`（还没有 Homebrew 的话先按 https://brew.sh 装好）。
4. `flutter doctor -v`，Xcode 一项没有报错。
5. 签名：开发者团队编号只放在本机的 `ios/Flutter/Signing.xcconfig`（已在 `.gitignore` 里，不提交）。
   `tools/install_ios.sh` 第一次运行时会从开发证书或 Xcode 里登录的账号找出团队编号自动写好；有几个团队时照
   `ios/Flutter/Signing.xcconfig.example` 手动写。
   **不要在 Xcode 的 Signing & Capabilities 里选 Team**，那会把团队编号写进 `project.pbxproj`。
6. 用 Xcode 打开工程时，如果提示 "Update to recommended settings" 或者转换工程格式，先不要接受：
   它会大面积改动工程文件，要单独评估。

### 第一次准备：iPhone

1. 用数据线连上 Mac，手机解锁，提示"要信任此电脑吗"时点信任。
2. 打开开发者模式：设置 → 隐私与安全性 → 开发者模式（手机连过一次 Xcode 后才出现），打开后手机会重启。
   第一次连时可以打开 Xcode → Window → Devices and Simulators，等它把这台手机准备好。
3. 用免费 Apple ID 第一次装好后，要在 设置 → 通用 → VPN 与设备管理 里信任你的开发者，App 才能打开。
4. 可选：在 Devices and Simulators 里选中手机，勾上 "Connect via network"，以后同一个 Wi-Fi 下不插线也能装。

### 装到手机上

```bash
bash tools/install_ios.sh
```

编译 Release 版并覆盖安装，**保留手机里的书和设置**；失败就停下并说明原因，绝不卸载。
连着几台设备时，在后面加设备名（运行后会列出来）。它会让 Xcode 自动生成、续签描述文件，
免费 Apple ID 装的 App 7 天后打不开时，再运行一次就好，数据还在。

### 调试

- 改界面：`flutter run` 跑在模拟器上（可以热重载）。
- 真机用 Release 版（上面的脚本），量性能用 `flutter run --profile`。
  较新的 iOS 限制了调试版需要的即时编译，真机上跑 Debug 版可能卡住或闪退。
- 日志：`flutter logs`，或者 Mac 上的"控制台"App 里选中手机。
  闪退报告在手机的 设置 → 隐私与安全性 → 分析与改进 → 分析数据，名字以 `Runner` 开头。
- 测试书：用 `tools/gen_test_books.py` 生成，隔空投送到手机，在"文件"App 里点开，选"大备读书"导入。

### 免费 Apple ID 的限制

- 装的 App 7 天后打不开，重新运行 `tools/install_ios.sh` 即可，数据还在。
- 最多同时装 3 个自己签名的 App。
- 换开发者团队（比如以后改用付费账号）后，系统不让覆盖安装旧团队签名的 App，只能先删掉（会清空书架和笔记）。
  换之前先在 我的 → 数据与存储 → 完整备份，在分享面板里选"存储到文件"；装好新版本后再从这里"从备份恢复"。
  从 TestFlight 或 App Store 装的版本和自己签名的版本也不能互相覆盖，同样先备份再删。

### 上传到 App Store Connect（TestFlight、App Store）

要付费的 Apple Developer Program 账号（个人每年 99 美元，国区 688 元）。

第一次：

1. Xcode → Settings → Apple Accounts 里登录付费账号。
2. `ios/Flutter/Signing.xcconfig` 的团队编号换成付费账号的（developer.apple.com → Account → Membership details 里的 Team ID）。
   之后 `tools/install_ios.sh` 装到自己手机上的也是这个团队签名的版本，描述文件一年一续，不再 7 天过期。
3. developer.apple.com → Certificates, IDs & Profiles → Identifiers 里登记 Bundle ID `com.dabeidushu.app`
   （不用勾额外的 Capabilities；听书的后台播放写在 Info.plist 里，不在这里）。
4. App Store Connect → App → 新建 App，Bundle ID 选 `com.dabeidushu.app`。

每次上传：

```bash
bash tools/upload_ios.sh
```

它先 archive，再用 Xcode 里登录的账号自动生成发布证书、签名并上传，Mac 上不用手动管证书。
**同一个构建号只能上传一次**：重新上传前把 `pubspec.yaml` 的构建号改大（按「发布新版本」第 1 步，`lib/app/app_info.dart` 一起改）。
上传后 10–30 分钟处理完，构建版本出现在 App Store Connect 的 TestFlight 页，再从这里加测试员或提交审核。

App 图标由 `tools/gen_app_icon_test.dart` 生成；iOS 图标特意编码成不带透明通道的 PNG，App Store 拒收带透明通道的 1024 图标。

## 生成和检查脚本（`tools/`）

| 做什么 | 命令 | 什么时候需要 |
|---|---|---|
| 生成界面文案的门面和繁体中文 | `python3 tools/gen_strings.py` | 改了 `lib/app/strings_zh_hans.dart` 或 `strings_en.dart` 之后（需要 `pip install opencc-python-reimplemented`） |
| 生成数据库代码 | `dart run build_runner build --delete-conflicting-outputs` | 改了 `lib/data/tables.dart` 等 drift 定义之后 |
| 生成 GB18030 / Big5 码表 | `python3 tools/gen_codec_tables.py` | 一般不需要（生成结果已提交） |
| 生成测试书 | `python3 tools/gen_test_books.py` | 做性能测试、手动试用时（内容是随机拼出来的文字，可以随便分享） |
| 检查依赖许可证 | `python3 tools/check_licenses.py` | 加了新依赖之后（只允许宽松协议） |
| 生成截图 | `flutter test tools/screens/app_screens_test.dart` | 改了界面、想看整体效果时（图片在 `build/screens/`） |
| 横排、竖排的排版和画页面耗时 | `flutter test tools/bench_vertical_test.dart` | 改了排版、画页面的代码之后（先用 `gen_test_books.py perf --sizes 1` 生成测试书；电脑上粗测，以真机为准） |
| PDF 长按选字的耗时 | `flutter test tools/bench_pdf_select_test.dart` | 改了 PDF 选字的代码之后（先用 `gen_test_books.py pdf` 生成双栏 PDF；电脑上粗测，以真机为准） |

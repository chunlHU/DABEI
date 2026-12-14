#!/usr/bin/env bash
# 打 iOS 的发布版并上传到 App Store Connect（之后在 TestFlight 里测试、提交 App Store 审核）。
#
# 用法（在 Mac 上、项目文件夹里）：
#   bash tools/upload_ios.sh
#
# 前提（详见 docs/building.md 的「上传到 App Store Connect」）：
# - 付费的 Apple Developer Program 账号，已在 Xcode → Settings → Apple Accounts 里登录；
# - ios/Flutter/Signing.xcconfig 里写的是这个付费账号的团队编号（免费 Apple ID 的团队不能上传）；
# - App Store Connect 里已经建好 Bundle ID 为 com.dabeidushu.app 的 App。
#
# 先 archive 再 export：两步都加 -allowProvisioningUpdates，让 Xcode 用登录的账号自动生成发布证书和描述文件，
# 不用手动去开发者网站下载。export 的目的地设成 upload，导出后直接传给 App Store Connect。
# 不用 `flutter build ipa`：工程配置里已有团队编号时，它不给 xcodebuild 加 -allowProvisioningUpdates，
# 第一次没有发布证书时会失败。
set -euo pipefail

cd "$(dirname "$0")/.."
SIGNING="ios/Flutter/Signing.xcconfig"
OUT="build/ios_upload"
ARCHIVE="$OUT/Runner.xcarchive"
LOG="$OUT/upload.log"

if [ "$(uname)" != "Darwin" ]; then
  echo "这个脚本只能在 Mac 上运行。"
  exit 1
fi
if ! command -v flutter >/dev/null 2>&1; then
  echo "找不到 flutter，请把 Flutter 的 bin 文件夹加到 PATH。"
  exit 1
fi
if ! command -v pod >/dev/null 2>&1; then
  echo "没装 CocoaPods（听书用的 flutter_tts 插件需要）：brew install cocoapods"
  exit 1
fi

team=""
if [ -f "$SIGNING" ]; then
  team="$(sed -n 's/^[[:space:]]*DEVELOPMENT_TEAM[[:space:]]*=[[:space:]]*\([A-Z0-9]\{10\}\)[[:space:]]*$/\1/p' "$SIGNING" | head -1)"
fi
if [ -z "$team" ] || [ "$team" = "XXXXXXXXXX" ]; then
  echo "${SIGNING} 里没有团队编号。"
  echo "请复制 ios/Flutter/Signing.xcconfig.example 为 ${SIGNING}，填上付费开发者账号的团队编号"
  echo "（developer.apple.com → Account → Membership details 里的 Team ID）。"
  exit 1
fi

version="$(sed -n 's/^version: *//p' pubspec.yaml)"
echo "打包 ${version}（团队 ${team}）并上传到 App Store Connect …"
echo "（版本号是 + 前面的部分，构建号是 + 后面的数；同一个构建号只能上传一次）"

rm -rf "$OUT"
mkdir -p "$OUT"
flutter build ios --config-only --release

echo "第 1 步：archive（几分钟）…"
if ! xcodebuild \
  -workspace ios/Runner.xcworkspace \
  -scheme Runner \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -archivePath "$ARCHIVE" \
  -allowProvisioningUpdates \
  archive >"$LOG" 2>&1; then
  echo "archive 失败。最后几行出错信息："
  grep -E 'error:|Signing|provisioning' "$LOG" | tail -20 || tail -30 "$LOG"
  echo "完整记录：$LOG"
  echo "签名相关的错误：确认 Xcode 里登录的是付费账号，${SIGNING} 里是它的团队编号。"
  echo "提示 bundle identifier 不可用时，先停下来，不要改包名。"
  exit 1
fi

cat >"$OUT/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>method</key>
	<string>app-store-connect</string>
	<key>destination</key>
	<string>upload</string>
	<key>teamID</key>
	<string>${team}</string>
	<key>signingStyle</key>
	<string>automatic</string>
	<key>manageAppVersionAndBuildNumber</key>
	<false/>
	<key>uploadSymbols</key>
	<true/>
</dict>
</plist>
PLIST

echo "第 2 步：签名并上传（视网速几分钟）…"
if ! xcodebuild \
  -exportArchive \
  -archivePath "$ARCHIVE" \
  -exportOptionsPlist "$OUT/ExportOptions.plist" \
  -exportPath "$OUT/export" \
  -allowProvisioningUpdates >>"$LOG" 2>&1; then
  echo "上传失败。最后几行出错信息："
  grep -E 'error|Error|ITMS-' "$LOG" | tail -20 || tail -30 "$LOG"
  echo "完整记录：$LOG"
  echo "常见原因："
  echo "  - 这个构建号已经上传过：pubspec.yaml 的构建号改大再传；"
  echo "  - App Store Connect 里还没建这个 App（Bundle ID com.dabeidushu.app）；"
  echo "  - Xcode 里的账号登录过期：Xcode → Settings → Apple Accounts 重新登录。"
  echo "archive 已经打好了，也可以在 Xcode → Window → Organizer 里选中它，点 Distribute App 手动上传。"
  exit 1
fi

echo "上传好了。App Store Connect 处理 10–30 分钟后，构建版本会出现在 TestFlight 页，"
echo "苹果也会发邮件；处理时发现问题（比如缺少隐私声明）同样会发邮件说明。"

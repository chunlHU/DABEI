#!/usr/bin/env bash
# 把最新代码装到连着 Mac 的 iPhone 上，保留手机里的书和设置。
#
# 用法（在 Mac 上、项目文件夹里）：
#   bash tools/install_ios.sh              # 只连着一台 iPhone / iPad 时
#   bash tools/install_ios.sh <设备名或编号>  # 连着几台时，装到指定的那台（名字和编号见运行后列出的清单）
#
# 先用 `flutter build ios --config-only` 生成工程配置，再用 xcodebuild 编译 Release 版，
# 最后用 Xcode 自带的 devicectl 覆盖安装。不直接用 `flutter build ios`：工程配置里已有团队编号时
# （Signing.xcconfig），它不给 xcodebuild 加 -allowProvisioningUpdates，描述文件不会自动续签，
# 而免费 Apple ID 的描述文件 7 天就过期，过期后就编译失败。
# 覆盖安装保留 App 的数据；失败就停下并说明原因，绝不卸载（卸载会清空书架、笔记和设置）。
#
# 第一次用之前：按 docs/building.md 的「iOS」一节准备好 Xcode、Apple ID 和手机的开发者模式。
set -euo pipefail

cd "$(dirname "$0")/.."
APP_ID="com.dabeidushu.app"
SIGNING="ios/Flutter/Signing.xcconfig"
DERIVED="build/ios_install"
APP="$DERIVED/Build/Products/Release-iphoneos/Runner.app"
LOG="build/ios_install.log"

if [ "$(uname)" != "Darwin" ]; then
  echo "这个脚本只能在 Mac 上运行。"
  exit 1
fi
if ! xcrun --find devicectl >/dev/null 2>&1; then
  echo "找不到 Xcode 的 devicectl。请从 App Store 装好 Xcode 并打开一次，再运行："
  echo "  sudo xcode-select -s /Applications/Xcode.app"
  exit 1
fi
if ! command -v flutter >/dev/null 2>&1; then
  echo "找不到 flutter，请把 Flutter 的 bin 文件夹加到 PATH。"
  exit 1
fi
# 听书用的 flutter_tts 还不支持 Swift Package Manager，Flutter 要用 CocoaPods 装它（pod install 由 Flutter 自动运行）
if ! command -v pod >/dev/null 2>&1; then
  echo "没装 CocoaPods（听书用的 flutter_tts 插件需要）。用 Homebrew 装："
  echo "  brew install cocoapods"
  echo "还没有 Homebrew 的话，先按 https://brew.sh 上的一行命令装好它。装完再运行这个脚本。"
  exit 1
fi

# ---------- 签名：本机的开发者团队编号 ----------

read_team() {
  [ -f "$SIGNING" ] || return 0
  sed -n 's/^[[:space:]]*DEVELOPMENT_TEAM[[:space:]]*=[[:space:]]*\([A-Z0-9]\{10\}\)[[:space:]]*$/\1/p' "$SIGNING" | head -1
}

# 钥匙串里能用来签名的开发证书属于哪些团队（证书的"组织单位"就是团队编号）
teams_from_certs() {
  security find-identity -v -p codesigning 2>/dev/null |
    sed -nE 's/^.*"((Apple Development|iPhone Developer): .*)"$/\1/p' |
    while IFS= read -r name; do
      security find-certificate -c "$name" -p 2>/dev/null |
        openssl x509 -noout -subject 2>/dev/null |
        grep -oE 'OU ?= ?[A-Z0-9]{10}' | grep -oE '[A-Z0-9]{10}$' || true
    done | sort -u
}

# Xcode → Settings → Accounts 里登录的账号属于哪些团队（Xcode 记在自己的偏好设置里）。
# 还没有开发证书时用它：有了团队编号，编译时 -allowProvisioningUpdates 会让 Xcode 自动生成证书。
# 每行：团队编号、团队名
teams_from_xcode() {
  defaults export com.apple.dt.Xcode - 2>/dev/null | /usr/bin/python3 -c '
import plistlib, sys
try:
    prefs = plistlib.loads(sys.stdin.buffer.read())
except Exception:
    sys.exit(0)
found = {}
def walk(x):
    if isinstance(x, dict):
        team = x.get("teamID")
        if isinstance(team, str) and len(team) == 10 and team.isalnum():
            found.setdefault(team, str(x.get("teamName", "")))
        for v in x.values():
            walk(v)
    elif isinstance(x, list):
        for v in x:
            walk(v)
walk(prefs)
for team, name in sorted(found.items()):
    print(team + "\t" + name)
' || true
}

team="$(read_team)"
# 照模板复制了但还没填（占位的 XXXXXXXXXX）也当作没有
[ "$team" = "XXXXXXXXXX" ] && team=""
if [ -z "$team" ]; then
  from="钥匙串里的开发证书"
  teams="$(teams_from_certs || true)"
  if [ -z "$teams" ]; then
    from="Xcode 里登录的账号"
    teams="$(teams_from_xcode)"
  fi
  count="$(printf '%s' "$teams" | grep -c . || true)"
  if [ "$count" = "1" ]; then
    team="$(printf '%s' "$teams" | cut -f1)"
    {
      echo "// 本机的签名设置，由 tools/install_ios.sh 从${from}找出来写好。不提交到仓库。"
      echo "DEVELOPMENT_TEAM = $team"
    } >"$SIGNING"
    echo "已从${from}找到开发者团队 ${team}，写进 ${SIGNING}（只在这台 Mac 上，不提交）。"
  elif [ "$count" = "0" ]; then
    echo "找不到开发者团队编号，没法签名。"
    if security find-identity -p codesigning 2>/dev/null | grep -qE 'Apple Development|iPhone Developer'; then
      echo "钥匙串里有开发证书，但系统认为它无效。常见原因是缺少苹果的中间证书："
      echo "  到 https://www.apple.com/certificateauthority/ 下载 \"Worldwide Developer Relations - G3\"，双击装进钥匙串。"
      echo "详细原因：security find-identity -p codesigning"
    else
      echo "请确认 Xcode → Settings → Apple Accounts 里登录了 Apple ID。"
    fi
    echo "也可以手动填：复制 ios/Flutter/Signing.xcconfig.example 为 ${SIGNING}，填上团队编号。"
    echo "团队编号查法：Xcode 打开 ios/Runner.xcworkspace，在 Runner → Signing & Capabilities 里临时选一下 Team，"
    echo "  运行 git diff ios/Runner.xcodeproj 看 DEVELOPMENT_TEAM 后面的 10 位编号，"
    echo "  记下后运行 git checkout ios/Runner.xcodeproj 撤销（团队编号不能提交）。"
    exit 1
  else
    echo "找到几个开发者团队（来自${from}）："
    printf '%s\n' "$teams" | awk -F'\t' '{printf "  %s  %s\n", $1, $2}'
    echo "请复制 ios/Flutter/Signing.xcconfig.example 为 ${SIGNING}，填上要用的那个，再运行这个脚本。"
    exit 1
  fi
fi

# ---------- 找手机 ----------

json="$(mktemp)"
trap 'rm -f "$json"' EXIT
xcrun devicectl list devices --json-output "$json" >/dev/null 2>&1 || true

# 每行：CoreDevice 编号、名字、型号、系统版本、UDID（xcodebuild 用）
parse_devices() {
  /usr/bin/python3 - "$1" <<'PY'
import json, sys
try:
    data = json.load(open(sys.argv[1]))
except Exception:
    sys.exit(0)
for d in data.get("result", {}).get("devices", []):
    hw = d.get("hardwareProperties", {})
    props = d.get("deviceProperties", {})
    conn = d.get("connectionProperties", {})
    if hw.get("platform") != "iOS" or hw.get("reality") != "physical":
        continue
    if conn.get("pairingState") != "paired":
        continue
    print("\t".join([
        d.get("identifier", ""),
        props.get("name", ""),
        hw.get("marketingName", ""),
        props.get("osVersionNumber", ""),
        hw.get("udid", ""),
    ]))
PY
}
devices="$(parse_devices "$json" || true)"

show_devices() {
  printf '%s\n' "$devices" | awk -F'\t' 'NF {printf "  %s（%s，iOS %s）编号 %s\n", $2, $3, $4, $1}'
}

want="${1:-}"
if [ -n "$want" ]; then
  line="$(printf '%s\n' "$devices" | awk -F'\t' -v w="$want" '$1==w || $2==w || $5==w' | head -1)"
  if [ -z "$line" ]; then
    echo "没找到设备：${want}。现在连着的设备："
    show_devices
    exit 1
  fi
else
  count="$(printf '%s' "$devices" | grep -c . || true)"
  if [ "$count" = "0" ]; then
    echo "没找到配对好的 iPhone。请检查："
    echo "  1. 用数据线连上 Mac，手机解锁，弹出\"要信任此电脑吗\"时点信任；"
    echo "  2. 手机上打开 设置 → 隐私与安全性 → 开发者模式（打开后会重启）；"
    echo "  3. 第一次连时，打开 Xcode → Window → Devices and Simulators，等它准备好这台手机。"
    echo "Xcode 看到的设备："
    xcrun devicectl list devices 2>/dev/null || true
    exit 1
  fi
  if [ "$count" != "1" ]; then
    echo "连着好几台设备，请指定装到哪一台："
    show_devices
    echo "例如：bash tools/install_ios.sh \"$(printf '%s\n' "$devices" | awk -F'\t' 'NF {print $2; exit}')\""
    exit 1
  fi
  line="$devices"
fi
device_id="$(printf '%s' "$line" | cut -f1)"
device_name="$(printf '%s' "$line" | cut -f2)"
udid="$(printf '%s' "$line" | cut -f5)"
destination="generic/platform=iOS"
[ -n "$udid" ] && destination="id=$udid"

# ---------- 编译 ----------

version="$(sed -n 's/^version: *//p' pubspec.yaml)"
echo "编译 Release 版 ${version}（团队 ${team}），装到 $device_name …"
flutter build ios --config-only --release
mkdir -p build
# -allowProvisioningUpdates：用 Xcode 里登录的 Apple ID 自动生成、续签描述文件，并登记这台手机
if ! xcodebuild \
  -workspace ios/Runner.xcworkspace \
  -scheme Runner \
  -configuration Release \
  -destination "$destination" \
  -derivedDataPath "$DERIVED" \
  -allowProvisioningUpdates \
  -allowProvisioningDeviceRegistration \
  build >"$LOG" 2>&1; then
  echo "编译失败。最后几行出错信息："
  grep -E 'error:|❌|Signing|provisioning' "$LOG" | tail -20 || tail -30 "$LOG"
  echo "完整记录：$LOG"
  echo "签名相关的错误：确认 Xcode → Settings → Accounts 里 Apple ID 还登录着；"
  echo "提示 bundle identifier 不可用时，先停下来，不要改包名。"
  exit 1
fi

# ---------- 覆盖安装 ----------

echo "安装到 ${device_name}（覆盖安装，保留数据）…"
if ! xcrun devicectl device install app --device "$device_id" "$APP"; then
  echo
  echo "安装失败，旧版本和数据都还在。常见原因："
  echo "  - 手机锁屏了：解锁后再运行一次；"
  echo "  - 开发者模式没开：设置 → 隐私与安全性 → 开发者模式；"
  echo "  - 手机上装着用别的开发者团队签名的版本：系统不让覆盖。"
  echo "    这时只能先在手机上删掉旧 App（会清空书架和笔记），请先确认要不要这样做。"
  exit 1
fi

if xcrun devicectl device process launch --device "$device_id" "$APP_ID" >/dev/null 2>&1; then
  echo "装好了，已在手机上打开。"
else
  echo "装好了。打不开的话：免费 Apple ID 第一次装，要在手机的"
  echo "  设置 → 通用 → VPN 与设备管理 里信任你的开发者，再点开 App。"
fi

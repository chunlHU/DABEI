#!/usr/bin/env bash
# 打一个给别人装的安卓安装包（正式签名），放进 build/release/，附 SHA-256 校验值和给朋友看的内测说明。
#
# 用法（在项目文件夹里）：
#   bash tools/build_release_apk.sh
#
# 第一次运行时还没有正式签名，脚本会带你生成一个：签名文件放在 ~/dabeidushu-signing/（不在项目里、不会提交），
# 密码写进 android/key.properties（已在 .gitignore 里）。
# 以后给别人的每一个安装包都必须用这同一个签名，对方才能覆盖升级——签名文件和密码一定要备份好。
set -euo pipefail
# 任何一步出错都要说出来，不能一声不响地停下
trap 'echo; echo "脚本在第 ${LINENO} 行出错停下了，原因见上面的输出。"' ERR

cd "$(dirname "$0")/.."
PROPS="android/key.properties"
KEY_DIR="$HOME/dabeidushu-signing"
KEY_FILE="$KEY_DIR/dabei-release.jks"
ALIAS="dabei"
OUT_DIR="build/release"

# ---------------- 找 keytool（Java 自带的签名工具） ----------------
# macOS 的 /usr/bin/keytool 在没装 Java 时只是个空壳，所以每个候选都试跑一下
KEYTOOL=""
for candidate in \
  "${JAVA_HOME:-}/bin/keytool" \
  "/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/keytool" \
  "$HOME/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/keytool" \
  "$(command -v keytool 2>/dev/null || true)" \
  "$(/usr/libexec/java_home 2>/dev/null || true)/bin/keytool"; do
  if [ -n "$candidate" ] && [ -x "$candidate" ] && "$candidate" -help >/dev/null 2>&1; then
    KEYTOOL="$candidate"
    break
  fi
done

need_keytool() {
  if [ -z "$KEYTOOL" ]; then
    echo "找不到 keytool（Java 自带的签名工具）。装了 Android Studio 的话它就在 Android Studio 里；"
    echo "请确认 Android Studio 装在\"应用程序\"文件夹里，或者把 JAVA_HOME 设成一个 JDK 的路径。"
    exit 1
  fi
}

# ---------------- 正式签名 ----------------
if [ ! -f "$PROPS" ]; then
  need_keytool
  if [ -f "$KEY_FILE" ]; then
    echo "找到了签名文件：${KEY_FILE}"
    echo "但项目里还没有 android/key.properties，请输入这个签名文件的密码："
    read -r -s -p "密码：" PW
    echo
    if ! "$KEYTOOL" -list -keystore "$KEY_FILE" -storepass "$PW" -alias "$ALIAS" >/dev/null 2>&1; then
      echo "密码不对（或者签名文件里没有 ${ALIAS} 这把钥匙）。再运行一次重新输入。"
      exit 1
    fi
  else
    echo "第一次打正式安装包：先生成你自己的签名。"
    echo
    echo "  · 签名就像 App 的\"印章\"：朋友装了这个印章的版本后，以后的更新必须是同一个印章才能覆盖安装。"
    echo "  · 签名文件会放在：${KEY_FILE}"
    echo "  · 签名文件和密码丢了，就再也没法给已经装了的人发更新——生成后请马上备份（见最后的提示）。"
    echo
    read -r -p "现在生成吗？(y/n) " yes
    case "$yes" in
      y | Y | yes | YES) ;;
      *) echo "没有生成，什么都没改。"; exit 1 ;;
    esac
    while true; do
      read -r -s -p "给签名设一个密码（至少 6 位，记好）：" PW
      echo
      read -r -s -p "再输一遍：" PW2
      echo
      if [ "${#PW}" -lt 6 ]; then
        echo "密码太短，至少 6 位。"
      elif [ "$PW" != "$PW2" ]; then
        echo "两次输入的不一样，重新输入。"
      else
        break
      fi
    done
    mkdir -p "$KEY_DIR"
    chmod 700 "$KEY_DIR"
    "$KEYTOOL" -genkeypair -keystore "$KEY_FILE" -storetype PKCS12 -alias "$ALIAS" \
      -keyalg RSA -keysize 2048 -validity 10000 \
      -storepass "$PW" -keypass "$PW" -dname "CN=Dabei Reader" >/dev/null
    chmod 600 "$KEY_FILE"
    echo "已生成签名文件：${KEY_FILE}"
  fi
  umask 077
  cat >"$PROPS" <<EOF
storeFile=$KEY_FILE
storePassword=$PW
keyAlias=$ALIAS
keyPassword=$PW
EOF
  chmod 600 "$PROPS"
  echo "已写好 android/key.properties（不会提交到 git）。"
  echo
  echo "★ 请现在就备份：把 ${KEY_FILE} 复制到 U 盘或网盘，密码记在密码管理器或纸上。两样都要。"
  echo
fi

store_file="$(grep '^storeFile=' "$PROPS" | cut -d= -f2-)"
if [ ! -f "$store_file" ]; then
  echo "android/key.properties 里写的签名文件找不到：${store_file}"
  echo "如果签名文件换了位置，改一下 key.properties 里 storeFile 那一行。"
  exit 1
fi

# ---------------- 打包 ----------------
version="$(grep '^version:' pubspec.yaml | awk '{print $2}')"
name="${version%%+*}"
build="${version##*+}"
# 构建号必须比官网上现在的大，老用户才会收到更新、才能覆盖安装
live_build="$(curl -fsS --max-time 8 https://dabeidushu.com/version.json 2>/dev/null |
  sed -n 's/.*"build": *\([0-9]*\).*/\1/p' | head -1 || true)"
if [ -n "$live_build" ] && [ "$build" -le "$live_build" ]; then
  echo "提醒：官网上现在的构建号是 ${live_build}，这次是 ${build}，不比它大——老用户不会收到这次更新。"
  echo "      发新版前请把 pubspec.yaml 的 version 和 lib/app/app_info.dart 一起改大（比如 0.9.1+901）。"
  echo "      只是重新打同一个版本的话，可以忽略这条提醒。"
  echo
fi
echo "1/3 构建安装包 v${name}（32 位和 64 位手机都能装，第一次要几分钟）…"
flutter build apk --release --target-platform android-arm,android-arm64

mkdir -p "$OUT_DIR"
apk="$OUT_DIR/dabeidushu-$name.apk"
cp build/app/outputs/flutter-apk/app-release.apk "$apk"

# ---------------- 核对签名 ----------------
echo "2/3 核对签名…"
apksigner=""
for sdk in "${ANDROID_HOME:-}" "${ANDROID_SDK_ROOT:-}" "$HOME/Library/Android/sdk" "$HOME/Android/Sdk"; do
  [ -n "$sdk" ] && [ -d "$sdk/build-tools" ] || continue
  for d in "$sdk"/build-tools/*/; do
    if [ -x "${d}apksigner" ]; then apksigner="${d}apksigner"; fi
  done
  [ -n "$apksigner" ] && break
done
if [ -n "$apksigner" ] && [ -n "$KEYTOOL" ]; then
  # apksigner 要用 Java：Mac 上 Java 一般只在 Android Studio 里，用和 keytool 同一套
  jdk_home="$(cd "$(dirname "$KEYTOOL")/.." && pwd)"
  store_pass="$(grep '^storePassword=' "$PROPS" | cut -d= -f2-)"
  key_alias="$(grep '^keyAlias=' "$PROPS" | cut -d= -f2-)"
  want="$("$KEYTOOL" -J-Duser.language=en -list -v -keystore "$store_file" -storepass "$store_pass" \
    -alias "$key_alias" 2>/dev/null || true)"
  want="$(printf '%s\n' "$want" | awk '/SHA256:/ && !f {print $2; f=1}' | tr -d ':' | tr 'A-F' 'a-f')"
  got="$(JAVA_HOME="$jdk_home" PATH="$jdk_home/bin:$PATH" "$apksigner" verify --print-certs "$apk" 2>/dev/null || true)"
  got="$(printf '%s\n' "$got" | awk -F': ' '/certificate SHA-256 digest/ && !f {print $2; f=1}')"
  if [ -z "$want" ] || [ -z "$got" ]; then
    echo "    核对工具没能运行，跳过（安装包是按 android/key.properties 的正式签名打的）。"
  elif [ "$want" != "$got" ]; then
    echo "这个安装包不是用你的正式签名签的（可能还是调试签名）。先别发给别人，检查 android/key.properties 指向的签名文件是否正确。"
    exit 1
  else
    echo "    签名正确（正式签名）。"
  fi
  # V1、V2 两种都要有：有的手机（如 ColorOS）的安装器没有 V1 的签名文件就装不上。
  # apksigner 按安装包的最低安卓版本（7.0）核对，7.0 起系统不看 V1，它就不检查 V1、一律报 false；
  # 所以假装最低是 6.0（23）让它把 V1 也验一遍
  schemes="$(JAVA_HOME="$jdk_home" PATH="$jdk_home/bin:$PATH" "$apksigner" verify -v --min-sdk-version 23 "$apk" 2>&1 || true)"
  if printf '%s\n' "$schemes" | grep -q "Verified using"; then
    for v in v1 v2; do
      if ! printf '%s\n' "$schemes" | grep -q "Verified using $v scheme.*: true"; then
        echo "这个安装包没有 ${v} 签名，有的手机会装不上。检查 android/app/build.gradle.kts 里的 enableV1Signing、enableV2Signing。"
        exit 1
      fi
    done
    echo "    V1、V2 签名都有。"
  elif printf '%s\n' "$schemes" | grep -q "DOES NOT VERIFY"; then
    printf '%s\n' "$schemes" | grep "ERROR" | head -3
    echo "这个安装包缺 V1 签名（或签名不完整），有的手机会装不上。检查 android/app/build.gradle.kts 里的 enableV1Signing。"
    exit 1
  else
    echo "    核对 V1、V2 的工具没能运行，跳过。"
  fi
else
  echo "    没找到核对工具，跳过（不影响安装包）。"
fi

# ---------------- 校验值和说明 ----------------
echo "3/3 生成校验值和内测说明…"
if command -v shasum >/dev/null 2>&1; then
  sha="$(shasum -a 256 "$apk" | awk '{print $1}')"
else
  sha="$(sha256sum "$apk" | awk '{print $1}')"
fi
echo "$sha  $(basename "$apk")" >"$apk.sha256"
sed -e "s/{VERSION}/$name/g" -e "s/{SHA256}/$sha/g" tools/beta_readme.txt >"$OUT_DIR/内测说明.txt"
size="$(du -h "$apk" | awk '{print $1}')"

# 版本清单：放到官网根目录，已经装了 App 的人打开 App 时会读到它，提示更新
bash tools/write_version_json.sh "$apk" "$OUT_DIR/version.json"

echo
echo "完成："
echo "  安装包：${apk}（${size}）"
echo "  校验值：${apk}.sha256"
echo "  给朋友的说明：${OUT_DIR}/内测说明.txt"
echo "  版本清单：${OUT_DIR}/version.json（上传到官网根目录，已安装的 App 靠它提示更新）"
echo
echo "把安装包和说明一起发给朋友。用微信发时，对方收到的文件名后面可能多了\".1\"，改回\".apk\"再打开。"

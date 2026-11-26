#!/usr/bin/env bash
# 把最新代码装到 USB 连着的安卓手机上，保留手机里的书和设置。
#
# 用法（在项目文件夹里）：
#   bash tools/install_android.sh            # 只连着一台设备时
#   bash tools/install_android.sh <设备编号>  # 同时连着手机和平板时，装到指定的那台（编号见运行后列出的清单）
#
# 和 `flutter run` / `flutter install` 的区别：那两个命令在覆盖安装失败时（比如小米手机上的
# "USB 安装"确认框没来得及点）会自动卸载旧版再装，卸载会清空书架、笔记和设置。
# 这个脚本只做覆盖安装（adb install -r），失败就停下并说明原因，绝不卸载。
set -euo pipefail

cd "$(dirname "$0")/.."
APP_ID="com.dabeidushu.app"
APK="build/app/outputs/flutter-apk/app-release.apk"

# 找 adb：PATH 里的，或 Android Studio 默认装的位置
ADB="$(command -v adb || true)"
for candidate in \
  "${ANDROID_HOME:-}/platform-tools/adb" \
  "${ANDROID_SDK_ROOT:-}/platform-tools/adb" \
  "$HOME/Library/Android/sdk/platform-tools/adb" \
  "$HOME/Android/Sdk/platform-tools/adb"; do
  if [ -z "$ADB" ] && [ -x "$candidate" ]; then ADB="$candidate"; fi
done
if [ -z "$ADB" ]; then
  echo "找不到 adb。请确认装了 Android Studio（它自带 adb），或把 platform-tools 加到 PATH。"
  exit 1
fi

# 确认手机连着、允许了 USB 调试
list="$("$ADB" devices 2>/dev/null || true)"
if ! printf '%s\n' "$list" | awk 'NR>1 && NF>=2 {found=1} END {exit !found}'; then
  # 一台都看不到：adb 后台服务有时会卡住，重启一次再看
  "$ADB" kill-server >/dev/null 2>&1 || true
  "$ADB" start-server >/dev/null 2>&1 || true
  sleep 2
  list="$("$ADB" devices 2>/dev/null || true)"
fi
devices="$(printf '%s\n' "$list" | awk 'NR>1 && $2=="device" {print $1}')"
unauthorized="$(printf '%s\n' "$list" | awk 'NR>1 && $2=="unauthorized" {print $1}')"
offline="$(printf '%s\n' "$list" | awk 'NR>1 && $2=="offline" {print $1}')"
if [ -n "$unauthorized" ]; then
  echo "设备还没允许这台电脑调试：解锁手机 / 平板，在弹出的\"允许 USB 调试吗？\"里勾\"始终允许\"再点允许，然后再运行一次。"
  echo "没看到弹窗：拔掉线重新插一次；还没有就在开发者选项里点\"撤销 USB 调试授权\"，再拔插一次。"
  exit 1
fi
count="$(printf '%s\n' "$devices" | grep -c . || true)"
if [ "$count" -eq 0 ]; then
  if [ -n "$offline" ]; then
    echo "设备连上了但处于\"离线\"状态（$offline）：拔掉线重新插；不行就在设备上关掉再打开\"USB 调试\"，再运行一次。"
    exit 1
  fi
  echo "电脑上一台设备都没看到（adb 的检测结果是空的）。请按顺序检查："
  echo "  1. 数据线：有的线只能充电、不能传数据。换一根原装线；用了转接头或扩展坞的话，直接插电脑上的接口试试。"
  echo "  2. USB 用途：在手机 / 平板上从屏幕顶部往下拉，点\"USB 连接方式\"那条通知，改成\"传输文件\"。"
  echo "     荣耀、华为：开发人员选项里还要打开\"'仅充电'模式下允许 ADB 调试\"。"
  echo "  3. 在开发人员选项里把\"USB 调试\"关掉再打开，拔插一次线，留意屏幕上的\"允许 USB 调试吗？\"弹窗。"
  echo "检查完再运行一次。下面是 adb 看到的设备列表，排查时可以参考："
  "$ADB" devices -l 2>&1 || true
  exit 1
fi
SERIAL="${1:-${ANDROID_SERIAL:-}}"
if [ -z "$SERIAL" ]; then
  if [ "$count" -gt 1 ]; then
    echo "连着不止一台设备，请在命令后面加上要装的那台的编号："
    for d in $devices; do
      model="$("$ADB" -s "$d" shell getprop ro.product.model 2>/dev/null | tr -d '\r')"
      echo "  bash tools/install_android.sh $d    # $model"
    done
    exit 1
  fi
  SERIAL="$devices"
elif ! printf '%s\n' "$devices" | grep -qx "$SERIAL"; then
  echo "没有找到编号是 $SERIAL 的设备。现在连着的：$devices"
  exit 1
fi
ADB_DEV=("$ADB" -s "$SERIAL")
MODEL="$("${ADB_DEV[@]}" shell getprop ro.product.model 2>/dev/null | tr -d '\r')"
# 变量名后面紧跟中文时要加花括号（macOS 自带的 bash 会把中文字节当成变量名的一部分）
echo "装到：${SERIAL}（${MODEL}）"

echo "1/3 构建安装包（release，第一次要几分钟）…"
flutter build apk --release --target-platform android-arm64

echo "2/3 覆盖安装到手机（保留书架、笔记和设置）…"
echo "    手机上如果弹出\"USB 安装\"确认，请尽快点\"继续安装\"。"
set +e
out="$("${ADB_DEV[@]}" install -r "$APK" 2>&1)"
code=$?
set -e
echo "$out"
if [ $code -ne 0 ] || ! printf '%s' "$out" | grep -q "Success"; then
  echo
  echo "安装没有成功，旧版和里面的数据都还在（脚本不会卸载）。"
  case "$out" in
    *INSTALL_FAILED_USER_RESTRICTED*|*"canceled by user"*|*"Install canceled"*)
      echo "原因：手机上的\"USB 安装\"确认没有点（或超时了）。解锁手机后再运行一次，弹出确认时点\"继续安装\"。"
      echo "如果一直不弹：开发者选项里打开\"USB 安装\"（需要插着 SIM 卡、登录小米账号）。" ;;
    *INSTALL_FAILED_UPDATE_INCOMPATIBLE*|*"signatures do not match"*)
      echo "原因：手机里的旧版和这次的安装包签名不一样（比如旧版是调试签名，这次用了正式签名），不能直接覆盖。"
      echo "保留数据的做法（只需要做一次）："
      echo "  1. 打开手机上的旧版：我的 → 数据与存储 → 备份全部数据。确认\"下载/大备读书\"里有了备份文件。"
      echo "  2. 再卸载旧版（卸载会删掉 App 里的书和笔记，所以一定先备份）。"
      echo "  3. 再运行一次这个脚本，装上新版。"
      echo "  4. 打开新版：我的 → 数据与存储 → 从备份恢复，选刚才的备份。"
      echo "  书的文件不在备份里：恢复后书架上的书显示\"文件不在这台手机上\"，重新导入同一个文件，进度和笔记会自动接上。" ;;
    *INSTALL_FAILED_VERSION_DOWNGRADE*)
      echo "原因：手机里的版本号比这次的高（安卓不允许用旧版本覆盖新版本）。请用版本号更大的安装包，先不要卸载。" ;;
    *INSUFFICIENT_STORAGE*)
      echo "原因：手机存储空间不够，清理一些空间后再运行。" ;;
    *)
      echo "请根据上面的报错信息排查，先不要卸载。" ;;
  esac
  exit 1
fi

echo "3/3 打开 App…"
"${ADB_DEV[@]}" shell monkey -p "$APP_ID" -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 || true
echo "完成。书架、笔记和设置都保留着。"

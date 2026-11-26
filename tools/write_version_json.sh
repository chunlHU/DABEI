#!/usr/bin/env bash
# 生成官网的版本清单 version.json：已经装了 App 的人打开 App 时读它，有新版本就提示更新。
#
# 用法（在项目文件夹里）：
#   bash tools/write_version_json.sh <安装包.apk> <输出的 version.json> [下载地址前缀]
#
# 版本号取 pubspec.yaml，更新说明取 tools/release_notes.txt，
# 下载地址 = 前缀 + 安装包文件名，前缀默认 https://dabeidushu.com/downloads/
# （App 只认官网、官网子域名和 github.com 的 https 地址）。
set -euo pipefail
cd "$(dirname "$0")/.."

apk="${1:?用法：bash tools/write_version_json.sh <安装包.apk> <输出的 version.json> [下载地址前缀]}"
out="${2:?缺少输出文件路径}"
base="${3:-https://dabeidushu.com/downloads/}"
case "$base" in */) ;; *) base="$base/" ;; esac
[ -f "$apk" ] || { echo "找不到安装包：$apk"; exit 1; }

version="$(grep '^version:' pubspec.yaml | awk '{print $2}')"
name="${version%%+*}"
build="${version##*+}"
case "$build" in '' | *[!0-9]*) echo "pubspec.yaml 的 version 要写成 1.2.3+123 的样子"; exit 1 ;; esac

if command -v shasum >/dev/null 2>&1; then
  sha="$(shasum -a 256 "$apk" | awk '{print $1}')"
else
  sha="$(sha256sum "$apk" | awk '{print $1}')"
fi
bytes="$(wc -c <"$apk" | tr -d ' ')"

notes=""
while IFS= read -r line || [ -n "$line" ]; do
  case "$line" in "" | "#"*) continue ;; esac
  esc="$(printf '%s' "$line" | sed -e 's/\\/\\\\/g' -e 's/"/\\"/g')"
  notes="${notes:+$notes,
}    \"$esc\""
done <tools/release_notes.txt

mkdir -p "$(dirname "$out")"
{
  echo "{"
  echo "  \"version\": \"$name\","
  echo "  \"build\": $build,"
  echo "  \"date\": \"$(date +%Y-%m-%d)\","
  echo "  \"notes\": ["
  echo "$notes"
  echo "  ],"
  echo "  \"android\": {"
  echo "    \"url\": \"$base$(basename "$apk")\","
  echo "    \"size\": $bytes,"
  echo "    \"sha256\": \"$sha\""
  echo "  }"
  echo "}"
} >"$out"

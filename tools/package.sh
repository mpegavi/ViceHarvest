#!/bin/sh
# 打包 dist/<id>-<version>.zip：内容是 scripts/<id>/...（ViceHook 安装器要的格式，install.bat -Mod <zip>）。
# id 和版本从 mod/manifest.ini 读。先跑测试（需要 lua5.4 或 lua）。
#   sh tools/package.sh
set -e
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

id=$(sed -n 's/^id[[:space:]]*=[[:space:]]*//p' mod/manifest.ini | tr -d '\r' | head -1)
version=$(sed -n 's/^version[[:space:]]*=[[:space:]]*//p' mod/manifest.ini | tr -d '\r' | head -1)

case "$id" in
  ''|*[!A-Za-z0-9_-]*) echo "manifest.ini: id 只能是字母、数字、- 和 _（现在是 '$id'）" >&2; exit 1 ;;
esac
case "$version" in
  [0-9]*.[0-9]*.[0-9]*) ;;
  *) echo "manifest.ini: version 要像 1.0.0（现在是 '$version'）" >&2; exit 1 ;;
esac
[ -f mod/main.lua ] || { echo "mod/main.lua 不见了" >&2; exit 1; }

# 先跑测试
if command -v lua5.4 >/dev/null 2>&1; then
  lua5.4 tools/test.lua
elif command -v lua >/dev/null 2>&1; then
  lua tools/test.lua
else
  echo "没找到 lua，跳过测试（装一个 lua5.4 再打包更保险）" >&2
fi

rm -rf dist/stage
mkdir -p "dist/stage/scripts/$id"
# mod 里的文件（存档和日志不要带进去）
(cd mod && find . -type f ! -name 'store.json' ! -name 'store.json.bad' ! -name 'mod.log' ! -name 'mod.old.log' ! -name 'config.ini' -print) |
  while read -r f; do
    mkdir -p "dist/stage/scripts/$id/$(dirname "$f")"
    cp "mod/$f" "dist/stage/scripts/$id/$f"
  done
# 说明文件一起放进去
for doc in README.md CHANGELOG.md LICENSE NOTICE.md; do
  [ -f "$doc" ] && cp "$doc" "dist/stage/scripts/$id/$doc"
done

rm -f "dist/$id-$version.zip"
(cd dist/stage && zip -qr "../$id-$version.zip" .)
rm -rf dist/stage
echo "做好了 dist/$id-$version.zip"
unzip -l "dist/$id-$version.zip" | sed -n '1,30p'

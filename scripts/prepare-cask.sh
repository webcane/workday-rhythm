#!/bin/bash
set -euo pipefail

fail() {
    printf '%s\n' "$1" >&2
    exit 1
}

output=$1
[[ $GITHUB_SHA =~ ^[0-9a-f]{40}$ ]] || fail "Некорректный SHA сборки."
tag="build-$GITHUB_SHA"
asset=Workday-Rhythm.zip
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

commit=$(gh api "repos/$GITHUB_REPOSITORY/commits/$tag" --jq .sha)
[[ $commit == "$GITHUB_SHA" ]] || fail "Тег $tag указывает на другой коммит."
release=$(gh release view "$tag" --repo "$GITHUB_REPOSITORY" --json isDraft,name,assets)
jq -e --arg asset "$asset" '
    .isDraft == false and any(.assets[]; .name == $asset and .size > 0)
' <<< "$release" >/dev/null || fail "Релиз $tag не содержит опубликованного архива $asset."

title=$(jq -r .name <<< "$release")
[[ $title =~ ^Workday\ Rhythm\ v(0\.[1-9][0-9]*)$ ]] || fail "Не удалось определить версию из названия релиза."
version=${BASH_REMATCH[1]}

gh release download "$tag" --repo "$GITHUB_REPOSITORY" --pattern "$asset" --dir "$work"
checksum=$(shasum -a 256 "$work/$asset" | cut -d ' ' -f 1)
ditto -x -k "$work/$asset" "$work/unpacked"
app="$work/unpacked/Workday Rhythm.app"
plist="$app/Contents/Info.plist"
[[ -f $plist ]] || fail "В корне архива отсутствует Workday Rhythm.app."
executable=$(/usr/libexec/PlistBuddy -c 'Print CFBundleExecutable' "$plist")
[[ -n $executable && $executable != */* && -x $app/Contents/MacOS/$executable ]] ||
    fail "В приложении отсутствует исполняемый файл."
codesign --verify --strict "$app"

minimum=$(/usr/libexec/PlistBuddy -c 'Print LSMinimumSystemVersion' "$plist")
case "$minimum" in
    14|14.0|14.0.0) macos=sonoma ;;
    15|15.0|15.0.0) macos=sequoia ;;
    26|26.0|26.0.0) macos=tahoe ;;
    *) fail "Добавьте в cask ограничение для macOS $minimum." ;;
esac

architectures=$(lipo -archs "$app/Contents/MacOS/$executable")
case "$architectures" in
    arm64) arch='  depends_on arch: :arm64' ;;
    x86_64) arch='  depends_on arch: :x86_64' ;;
    'arm64 x86_64'|'x86_64 arm64') arch='' ;;
    *) fail "Неизвестные архитектуры: $architectures." ;;
esac

{
    cat <<CASK
cask "workday-rhythm" do
  version "$version,$GITHUB_SHA"
  sha256 "$checksum"

  url "https://github.com/$GITHUB_REPOSITORY/releases/download/build-#{version.csv.second}/$asset"
  name "Workday Rhythm"
  desc "Таймер рабочего дня для macOS"
  homepage "https://github.com/$GITHUB_REPOSITORY"

  depends_on macos: :$macos
CASK
    if [[ -n $arch ]]; then
        printf '%s\n' "$arch"
    fi
    cat <<'CASK'

  app "Workday Rhythm.app"
end
CASK
} > "$output"
ruby -c "$output"

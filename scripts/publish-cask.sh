#!/bin/bash
set -euo pipefail

candidate=$1
tap_url=git@github.com:webcane/homebrew-workday-rhythm.git
cask=Casks/workday-rhythm.rb
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

cask_version() {
    local version
    version=$(sed -nE 's/^  version "([0-9]+\.[0-9]+(\.[0-9]+)?),[0-9a-f]{40}"$/\1/p' "$1")
    [[ $version =~ ^[0-9]+\.[0-9]+(\.[0-9]+)?$ ]] || {
        printf 'Не удалось определить версию в %s.\n' "$1" >&2
        return 1
    }
    printf '%s\n' "$version"
}

new_version=$(cask_version "$candidate")
if [[ -n ${HOMEBREW_TAP_DEPLOY_KEY:-} ]]; then
    umask 077
    printf '%s\n' "$HOMEBREW_TAP_DEPLOY_KEY" > "$work/key"
    unset HOMEBREW_TAP_DEPLOY_KEY
    curl --fail --silent --show-error https://api.github.com/meta |
        jq -er '.ssh_keys[] | select(startswith("ssh-ed25519 ")) | "github.com " + .' > "$work/known_hosts"
    export GIT_SSH_COMMAND="ssh -i '$work/key' -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=yes -o UserKnownHostsFile='$work/known_hosts'"
else
    printf 'Не задан секрет HOMEBREW_TAP_DEPLOY_KEY.\n' >&2
    exit 1
fi

git clone --depth 1 "$tap_url" "$work/tap"
branch=$(git -C "$work/tap" symbolic-ref --short HEAD)
current="$work/tap/$cask"

for attempt in 1 2 3; do
    if [[ -f $current ]]; then
        current_version=$(cask_version "$current")
        order=$(ruby -rrubygems -e 'puts Gem::Version.new(ARGV[0]) <=> Gem::Version.new(ARGV[1])' "$current_version" "$new_version")
        if (( order > 0 )); then
            printf 'В tap уже опубликована более новая версия %s.\n' "$current_version"
            exit 0
        fi
        if [[ $current_version == "$new_version" ]]; then
            if cmp -s "$candidate" "$current"; then
                printf 'Версия %s уже опубликована.\n' "$new_version"
                exit 0
            fi
            printf 'Данные версии %s расходятся с опубликованным cask.\n' "$new_version" >&2
            exit 1
        fi
    fi

    mkdir -p "$(dirname "$current")"
    cp "$candidate" "$current"
    git -C "$work/tap" add -- "$cask"
    git -C "$work/tap" -c user.name='github-actions[bot]' \
        -c user.email='41898282+github-actions[bot]@users.noreply.github.com' \
        commit -m "Обновить Workday Rhythm до $new_version"
    if git -C "$work/tap" push origin "HEAD:refs/heads/$branch"; then
        exit 0
    fi

    if (( attempt < 3 )); then
        git -C "$work/tap" fetch --depth 1 origin "refs/heads/$branch"
        git -C "$work/tap" reset --hard FETCH_HEAD
    fi
done

printf 'Не удалось обновить Homebrew tap. Повторите запуск workflow.\n' >&2
exit 1

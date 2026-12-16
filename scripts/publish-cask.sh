#!/bin/bash
set -euo pipefail

candidate=$1
tap_url=git@github.com:webcane/homebrew-workday-rhythm.git
cask=Casks/workday-rhythm.rb
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

cask_build_number() {
    local number
    number=$(sed -nE 's/^  version "0\.([1-9][0-9]*),[0-9a-f]{40}"$/\1/p' "$1")
    [[ $number =~ ^[1-9][0-9]*$ ]] || {
        printf 'Не удалось определить номер сборки в %s.\n' "$1" >&2
        return 1
    }
    printf '%s\n' "$number"
}

new_number=$(cask_build_number "$candidate")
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
        current_number=$(cask_build_number "$current")
        if (( current_number > new_number )); then
            printf 'В tap уже опубликована более новая версия 0.%s.\n' "$current_number"
            exit 0
        fi
        if (( current_number == new_number )); then
            if cmp -s "$candidate" "$current"; then
                printf 'Версия 0.%s уже опубликована.\n' "$new_number"
                exit 0
            fi
            printf 'Данные версии 0.%s расходятся с опубликованным cask.\n' "$new_number" >&2
            exit 1
        fi
    fi

    mkdir -p "$(dirname "$current")"
    cp "$candidate" "$current"
    git -C "$work/tap" add -- "$cask"
    git -C "$work/tap" -c user.name='github-actions[bot]' \
        -c user.email='41898282+github-actions[bot]@users.noreply.github.com' \
        commit -m "Обновить Workday Rhythm до 0.$new_number"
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

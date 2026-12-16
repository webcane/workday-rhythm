#!/bin/bash
set -euo pipefail

tag=$1
if [[ ! $tag =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]]; then
    printf 'Укажите версию в формате vMAJOR.MINOR.PATCH, например v0.2.0.\n' >&2
    exit 1
fi

ref="refs/tags/$tag"
if git show-ref --verify --quiet "$ref"; then
    if [[ $(git rev-parse "$ref^{commit}") != "$(git rev-parse HEAD)" ]]; then
        printf 'Тег %s уже указывает на другой коммит.\n' "$tag" >&2
        exit 1
    fi
else
    git tag -a "$tag" -m "Workday Rhythm $tag"
fi
git push origin "$ref:$ref"

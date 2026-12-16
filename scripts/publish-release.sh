#!/bin/bash
set -euo pipefail

archive=$1
notes=$2
asset=${archive##*/}
tag="build-$GITHUB_SHA"
repo="repos/$GITHUB_REPOSITORY"
size=$(stat -f '%z' "$archive")

verify_tag() {
    tag_object=$(gh api "$repo/git/matching-refs/tags/$tag" |
        jq -c --arg ref "refs/tags/$tag" '.[] | select(.ref == $ref) | .object')
    if [ -z "$tag_object" ]; then
        return 1
    fi
    while [ "$(printf '%s' "$tag_object" | jq -r .type)" = tag ]; do
        object_sha=$(printf '%s' "$tag_object" | jq -r .sha)
        tag_object=$(gh api "$repo/git/tags/$object_sha" --jq .object)
    done
    printf '%s' "$tag_object" | jq -e --arg sha "$GITHUB_SHA" '.type == "commit" and .sha == $sha' >/dev/null
}

releases=$(gh api --paginate "$repo/releases?per_page=100")
release=$(printf '%s' "$releases" | jq -cs --arg tag "$tag" '
    [ .[][] | select(.tag_name == $tag) ] |
    if length > 1 then error("Несколько релизов с одним тегом") else .[0] // empty end
')
if [ -n "$release" ] && [ "$(printf '%s' "$release" | jq -r .draft)" = false ]; then
    verify_tag
    printf '%s' "$release" | jq -e --arg asset "$asset" '
        any(.assets[]; .name == $asset and .state == "uploaded" and .size > 0)
    ' >/dev/null
    exit 0
fi

refs=$(gh api "$repo/git/matching-refs/tags/$tag")
if printf '%s' "$refs" | jq -e --arg ref "refs/tags/$tag" 'all(.[]; .ref != $ref)' >/dev/null; then
    gh api "$repo/git/refs" -f ref="refs/tags/$tag" -f sha="$GITHUB_SHA" >/dev/null
fi
verify_tag

if [ -z "$release" ]; then
    gh release create "$tag" --repo "$GITHUB_REPOSITORY" --verify-tag --draft \
        --title "Workday Rhythm v0.$GITHUB_RUN_NUMBER" --notes-file "$notes"
fi

gh release upload "$tag" "$archive" --repo "$GITHUB_REPOSITORY" --clobber
gh api --paginate "$repo/releases?per_page=100" | jq -es --arg tag "$tag" --arg asset "$asset" --argjson size "$size" '
    any(.[][]; .tag_name == $tag and .draft and
        any(.assets[]; .name == $asset and .state == "uploaded" and .size == $size))
' >/dev/null
verify_tag
gh release edit "$tag" --repo "$GITHUB_REPOSITORY" --draft=false

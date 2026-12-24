#!/usr/bin/env bash
# Dependabot が Rust の版を上げる PR を、Windows と Mac の確認が両方成功していたらマージし、
# マージしたら true を出力する。版のファイルだけを変える PR に限る。失敗した PR は開いたまま残す
set -euo pipefail
repo=$GITHUB_REPOSITORY
file=.github/rust/rust-toolchain.toml
merged=false

prs=$(gh api "repos/$repo/pulls?state=open&base=main&per_page=100" \
  --jq '.[] | select(.user.login == "dependabot[bot]" and (.draft | not)) | "\(.number) \(.head.sha)"')
while read -r number sha; do
  [ -n "$number" ] || continue
  files=$(gh api --paginate "repos/$repo/pulls/$number/files" --jq '.[].filename')
  [ "$files" = "$file" ] || continue
  windows=$(gh api "repos/$repo/commits/$sha/check-runs?per_page=100" \
    --jq '[.check_runs[] | select(.name == "check (windows-latest)")] | sort_by(.started_at) | last | .conclusion // "none"')
  mac=$(gh api "repos/$repo/commits/$sha/status?per_page=100" \
    --jq '[.statuses[] | select(.context == "Mac の確認")][0].state // "none"')
  echo "#$number: Windows $windows, Mac $mac" >&2
  if [ "$windows" = success ] && [ "$mac" = success ]; then
    # --match-head-commit: 確認の後に push されていたらマージしない
    if gh pr merge "$number" --repo "$repo" --squash --match-head-commit "$sha" >&2; then
      merged=true
    else
      echo "::warning::#$number をマージできませんでした" >&2
    fi
  fi
done <<< "$prs"
echo "$merged"

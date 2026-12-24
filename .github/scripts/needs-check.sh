#!/usr/bin/env bash
# この PR で <windows|mac|lint> の確認が必要かを調べ、true / false を出力する（経過は標準エラーに出す）
#   - 下書きの PR では要らない
#   - PR で対象のファイルが変わっていなければ要らない
#   - 変わっていても、最後に成功したコミットの後に対象のファイルを変えていなければ要らない
# 環境変数: GH_TOKEN / GITHUB_REPOSITORY / PR（番号）/ HEAD_SHA（PR の先頭のコミット）
set -eo pipefail
kind=$1
repo=$GITHUB_REPOSITORY
log() { echo "$kind: $*" >&2; }

files_re='^(src/|src-tauri/|static/|package(-lock)?\.json$|(svelte|vite)\.config\.js$|tsconfig\.json$|\.github/(scripts/|rust/|actions/|workflows/(build|mac-[a-z]+)\.yml$))'
[ "$kind" = lint ] && files_re='^\.github/'

passed() { # <コミット> でこの確認が成功しているか
  case "$kind" in
    windows) n=$(gh api "repos/$repo/commits/$1/check-runs?per_page=100" \
      --jq '[.check_runs[] | select(.name == "check (windows-latest)" and .conclusion == "success")] | length') ;;
    lint) n=$(gh api "repos/$repo/commits/$1/check-runs?per_page=100" \
      --jq '[.check_runs[] | select(.name == "lint" and .conclusion == "success")] | length') ;;
    # Mac は先に終わった方が付けるステータスを見る（mac-check.yml）
    mac) n=$(gh api "repos/$repo/commits/$1/status?per_page=100" \
      --jq '[.statuses[] | select(.context == "Mac の確認" and .state == "success")] | length') ;;
    *) echo "使い方: needs-check.sh windows|mac|lint" >&2; exit 2 ;;
  esac
  [ "$n" -gt 0 ]
}

# 下書きかどうかはイベントの中身ではなく、いまの PR から読む。下書きで作ってすぐ Ready にすると
# 2 つの実行が同時に始まり、後から来た「作成（下書き）」の方が「Ready」の方を取り消すことがあるため
if [ "$(gh api "repos/$repo/pulls/$PR" --jq .draft)" = true ]; then
  log "下書きの PR なので何もしません"
  echo false
  exit
fi

files=$(gh api --paginate "repos/$repo/pulls/$PR/files" --jq '.[].filename')
if ! grep -qE "$files_re" <<< "$files"; then
  log "対象のファイルは変わっていません"
  echo false
  exit
fi

commits=$(gh api --paginate "repos/$repo/pulls/$PR/commits" --jq '.[].sha' | tail -n 30 | tac)
for c in $commits; do
  if passed "$c"; then
    since=$(gh api "repos/$repo/compare/$c...$HEAD_SHA" --jq '.files[].filename')
    log "${c:0:7} で成功済み。その後に変わったファイル: $(tr '\n' ' ' <<< "$since")"
    if ! grep -qE "$files_re" <<< "$since"; then
      log "確認は済んでいます"
      echo false
      exit
    fi
    break
  fi
done
echo true

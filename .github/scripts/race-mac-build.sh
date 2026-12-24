#!/usr/bin/env bash
# Intel 用の実行ファイルをビルドする。Apple Silicon のランナーで動いている同じビルド（release-mac-arm.yml）が
# 先に終わったら、こちらを止めてその実行ファイルを使う。Apple Silicon 側を見つけられない・失敗した・
# 取り込めないときは、こちらのビルドを最後まで続ける（それだけでリリースできる）
# 環境変数: GH_TOKEN / GITHUB_REPOSITORY / TARGET / RACE_ID（Apple Silicon 側の目印）/
#           CACHE_HIT（"true" ならキャッシュあり）/ POLL（確認の間隔。秒）
set -uo pipefail
set -m # ビルドを別のプロセスグループにして、子の cargo や rustc ごと止められるようにする
api="repos/$GITHUB_REPOSITORY/actions"
bin="src-tauri/target/$TARGET/release/clipo"
run="" build=""

# shellcheck disable=SC2016 # $ENV はシェルではなく jq の変数
find_run() {
  gh api "$api/workflows/release-mac-arm.yml/runs?event=workflow_dispatch&per_page=20" \
    --jq '[.workflow_runs[] | select(.display_title | endswith(" " + $ENV.RACE_ID))][0].id // empty' 2>/dev/null
}
cancel_arm() {
  [ -n "$run" ] || run=$(find_run)
  [ -n "$run" ] || return 0
  gh api -X POST "$api/runs/$run/cancel" --silent 2>/dev/null || true
}
take_arm() { # Apple Silicon 側の実行ファイルを確かめて置く
  local dir
  dir=$(mktemp -d)
  gh run download "$run" --repo "$GITHUB_REPOSITORY" -n clipo-x86_64 -D "$dir" || return 1
  [ "$(lipo -archs "$dir/clipo")" = x86_64 ] || return 1
  kill -TERM -- "-$build" 2>/dev/null
  wait "$build" 2>/dev/null
  mkdir -p "$(dirname "$bin")"
  cp "$dir/clipo" "$bin" && chmod +x "$bin"
}

# トークンはビルドに渡さない
env -u GH_TOKEN npm run tauri -- build --target "$TARGET" --no-bundle --ci &
build=$!

if [ "${CACHE_HIT:-}" != true ]; then
  # 途中で止めると、作りかけのキャッシュが保存されて次から使われてしまう
  echo "キャッシュがないので、作るために最後までビルドします"
  cancel_arm
else
  while kill -0 "$build" 2>/dev/null; do
    sleep "${POLL:-10}"
    [ -n "$run" ] || run=$(find_run)
    [ -n "$run" ] || continue
    state=$(gh api "$api/runs/$run" --jq '.status + "/" + (.conclusion // "")' 2>/dev/null)
    case "$state" in
      completed/success)
        # こちらも終わっていれば、こちらのものを使う
        kill -0 "$build" 2>/dev/null || break
        if take_arm; then
          echo "::notice::Apple Silicon のランナーのビルドが先に終わったので、それを使います"
          exit 0
        fi
        kill -0 "$build" 2>/dev/null || break
        echo "::warning::Apple Silicon 側の実行ファイルを取り込めないので、こちらのビルドを続けます"
        break ;;
      completed/*)
        echo "Apple Silicon 側は終わりました（${state}）。こちらのビルドを続けます"
        break ;;
    esac
  done
fi

wait "$build"
code=$?
cancel_arm
[ "$code" -eq 0 ] && echo "::notice::Intel のランナーのビルドを使います"
exit "$code"

#!/usr/bin/env bash
#
# 全サブモジュールを sync 規則で最新化する。
# 作業開始前に必ず実行すること（CLAUDE.md の最重要ルール）。
#
#   ./scripts/sync-submodules.sh
#
# 方針: 「リモートで生きているブランチなら ff で追従、死んでいれば最新の既定ブランチへ」。
#   sync 後、各サブモジュールは『生きているブランチの最新』か『最新の既定ブランチ』のどちらかに
#   いることが保証される（未コミット変更ありを除く）。submodule ポインタは一切動かさない。
#
#     - 未コミット変更あり            → 触らずスキップ（親ブランチより遅れていれば警告も）
#     - ブランチ上 & origin に同名あり → ff-only で追従（PR 進行中・共有ブランチ。分岐時は警告のみ。
#                                       親ブランチより遅れていれば警告も）
#     - ブランチ上 & origin に同名なし → マージ先が分かればマージ先へ、分からなければ
#                                       既定ブランチ（既定ブランチ）へ切り替えて最新化（残骸掃除）
#     - detached HEAD                → 既定ブランチへ切り替えて最新化
#
#   特定ブランチから作業を始めたい場合は、対象リポでそのブランチへ checkout してから
#   sync を実行する（生きているブランチは ff されるので最新から作業を始められる）。
#
#   fetch は重いので「全リポ 1 波」の並列 fetch で高速化する。
#   並列度は SYNC_JOBS で上書き可能（既定: fetch は対象数に自動スケール）。
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
# shellcheck source=scripts/_common.sh
source "$ROOT/scripts/_common.sh"

ws_setup_git_auth

if [[ ! -f .gitmodules ]]; then
  echo "⚠️  .gitmodules がありません。まだサブモジュールが登録されていない可能性があります。"
  echo "    make add REPO=owner/name で追加してください。"
  exit 0
fi

echo "🔄 サブモジュール定義を同期..."
git submodule sync --recursive >/dev/null

# .gitmodules に追加されたばかりのリポジトリを既存 clone でも取得する（初期化済みには触らない）
ws_init_missing

echo "⬇️  リモートを並列 fetch..."
ws_parallel_fetch "${SYNC_JOBS:-}"

echo "🔁 各サブモジュールを最新化（生きているブランチは ff / 死んだブランチは既定ブランチへ）..."
while IFS= read -r path; do
  [[ -z "$path" ]] && continue
  ws_sync_update "$path"
done < <(ws_toplevel_paths)

echo "📌 ネスト submodule を記録値へ揃える（各サブモジュール内の -dirty 防止）..."
ws_pin_nested

echo ""
echo "✅ 完了。ブランチ状況は make branch-status で確認できます。"
echo "   （workspace 側は ignore=all のため submodule の変化は git status に出ません）"

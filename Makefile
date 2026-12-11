.DEFAULT_GOAL := help
.PHONY: help sync reset add candidates init status branch-status test

## help: タスク一覧を表示
help:
	@echo "workspace タスク一覧"
	@echo ""
	@grep -E '^## ' $(MAKEFILE_LIST) | sed -E 's/^## /  make /'
	@echo ""

## sync: 全サブモジュールを最新化する（作業開始前に実行）
sync:
	@./scripts/sync-submodules.sh

## reset: 全サブモジュールを既定ブランチの最新へ戻す（未コミット変更は stash に退避）
reset:
	@./scripts/reset-submodules.sh

## add: リポジトリを repos/ に submodule 追加する（例: make add REPO="dotfiles owner/name"）
add:
	@./scripts/add-submodule.sh $(REPO)

## candidates: 自分のリポジトリのうち未登録のものを一覧する
candidates:
	@./scripts/candidates.sh $(OWNER)

## init: 初回セットアップ。全サブモジュールを取得する
init:
	@./scripts/init-submodules.sh

## status: 各サブモジュールが今どのブランチにいるかを一覧する
status:
	@./scripts/branch-status.sh

## branch-status: status のエイリアス
branch-status: status

## test: スクリプト群のテストを実行する
test:
	@./tests/test-scripts.sh

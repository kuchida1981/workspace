# `ignore = all` でも `git add -A` すると submodule ポインタがステージされる

- 対象リポ: `workspace` 自身
- 記録日: 2026-12-11

## 要点

`.gitmodules` に `ignore = all` を付けていても、`git add -A` や `git add .` を実行すると `repos/*` の gitlink（submodule ポインタ）更新がステージされてしまいます。コミット対象ファイルを明示して `git add` してください。

## 背景

`ignore = all` は `git status` や `git diff` / `git show` などの表示時にサブモジュールの変更を隠す設定です。しかし `make init` や `make sync` によって各サブモジュールが更新された状態で `git add -A` を行うと、インデックス上の gitlink が新しいコミット SHA へ更新されてコミットに含まれてしまいます（ローカルの `git status` や `git show` では差分が見えないため気付きにくい）。

## 対処・使い方

- workspace 側をコミットするときは `git add -A` / `git add .` を避け、対象ファイルを個別に指定する（例: `git add README.md scripts/`）。
- 誤って `repos/*` をコミットしてしまった場合は、以下で確認・復元する:

```bash
git show --ignore-submodules=none --stat HEAD
git checkout HEAD~1 -- repos/   # 混入させたのが直前のコミットの場合
git commit --amend --no-edit    # push 済みなら amend せず、新しいコミットを作る
```

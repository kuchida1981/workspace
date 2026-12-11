#!/usr/bin/env bash
#
# workspace スクリプト共通ヘルパー（source して使用）。
# 単体実行はしない。
#
# 設計メモ（重要）:
#   workspace は各サブモジュールの「どのブランチ・どのコミットか」を追跡しない。
#   .gitmodules に `ignore = all` を付け（理由は README / docs/CONCEPT.md 参照）、
#   sync は submodule ポインタを動かさない。
#
#   sync の規則は「リモートで生きているブランチなら ff で追従、死んでいれば最新の既定ブランチへ」。
#   fetch は --prune 前提（マージ済みで消えたリモートブランチは origin/ からも消える）ので、
#   origin に同名ブランチが在る = PR 進行中・共有ブランチ、無い = マージ済み残骸かローカル放置、
#   と判定できる。ここではそのための共通処理を提供する。
#

_WS_ASKPASS_FILE=""

# ws_setup_git_auth が作成した一時 askpass スクリプトを削除する。
ws_cleanup_git_auth() {
  if [[ -n "${_WS_ASKPASS_FILE:-}" && -f "$_WS_ASKPASS_FILE" ]]; then
    rm -f "$_WS_ASKPASS_FILE"
  fi
  _WS_ASKPASS_FILE=""
}

# GIT_CONFIG_COUNT / KEY / VALUE の末尾に Git 設定を 1 件追加して export する。
#   コマンド引数にトークンを出さず、git submodule 等の子プロセスにも設定を伝播させるため。
ws_append_git_config() {
  local key="$1" val="$2" count
  count="${GIT_CONFIG_COUNT:-0}"
  export "GIT_CONFIG_KEY_${count}=${key}"
  export "GIT_CONFIG_VALUE_${count}=${val}"
  export GIT_CONFIG_COUNT="$((count + 1))"
}

# GitHub へのアクセスに SSH ではなく HTTPS を使うべきか判定する。
#   WS_GIT_PROTOCOL=https|ssh|auto（既定: auto）で上書き可能。
#   auto のときは origin が https://、または SSH 鍵エージェントも ~/.ssh 鍵も見当たらない場合（コンテナ等）に真。
ws_should_use_https() {
  local mode="${WS_GIT_PROTOCOL:-auto}" origin_url=""
  case "$mode" in
    https) return 0 ;;
    ssh)   return 1 ;;
    auto|"")
      origin_url="$(git remote get-url origin 2>/dev/null || true)"
      [[ "$origin_url" == https://* ]] && return 0
      if [[ -z "${SSH_AUTH_SOCK:-}" ]] \
        && ! compgen -G "$HOME/.ssh/id_*" >/dev/null 2>&1 \
        && [[ ! -f "$HOME/.ssh/config" ]]; then
        return 0
      fi
      return 1
      ;;
    *)
      echo "  ⚠ 未知の WS_GIT_PROTOCOL=$mode（auto として扱います）" >&2
      WS_GIT_PROTOCOL=auto ws_should_use_https
      return $?
      ;;
  esac
}

# コンテナ / PAT 環境向けに Git と gh CLI の認証・HTTPS 読み替えをセットアップする。
#   .gitmodules の SSH URL（git@github.com:...）は書き換えず、環境変数経由で一時的に
#   HTTPS へ変換し、PAT（GITHUB_TOKEN / GH_TOKEN / GITHUB_PERSONAL_ACCESS_TOKEN）があれば
#   GIT_ASKPASS（プロセス引数や .git/config に秘密を残さない）と GH_TOKEN を構成する。
ws_setup_git_auth() {
  local token="${GITHUB_TOKEN:-${GH_TOKEN:-${GITHUB_PERSONAL_ACCESS_TOKEN:-}}}"
  if [[ -n "$token" && -z "${GH_TOKEN:-}" ]]; then
    export GH_TOKEN="$token"
  fi

  if ws_should_use_https; then
    ws_append_git_config "url.https://github.com/.insteadOf" "git@github.com:"
    ws_append_git_config "url.https://github.com/.insteadOf" "ssh://git@github.com/"
    if [[ -n "$token" && -z "${GIT_ASKPASS:-}" ]]; then
      _WS_ASKPASS_FILE="$(mktemp "${TMPDIR:-/tmp}/ws-git-askpass.XXXXXX")"
      chmod 700 "$_WS_ASKPASS_FILE"
      cat > "$_WS_ASKPASS_FILE" <<'EOF'
#!/usr/bin/env sh
case "${1:-}" in
  *[Uu]sername*) printf '%s\n' "x-access-token" ;;
  *) printf '%s\n' "${WS_GIT_TOKEN:-}" ;;
esac
EOF
      export WS_GIT_TOKEN="$token"
      export GIT_ASKPASS="$_WS_ASKPASS_FILE"
      export GIT_TERMINAL_PROMPT=0
      trap ws_cleanup_git_auth EXIT
    fi
  fi
}

# 初期化済みサブモジュール（ネスト含む）の origin を並列 fetch する。
#
# なぜ自前並列か:
#   git submodule update の fetch は --jobs を渡しても事実上ほぼ直列で、
#   リポ毎の SSH ハンドシェイク + 応答待ち(~2-3s)がリポ数ぶん積み上がり ~50s になる。
#   ここで重い fetch だけを xargs -P で「全リポ 1 波」で流すと、wall-clock は
#   最も遅い 1 リポの fetch(~3s) まで縮む（接続多重化より並列度のほうが効く）。
#
#   $1: 並列度。空なら対象数に自動スケールし常に 1 波で流す（上限 CAP）。
ws_parallel_fetch() {
  local cap=48 paths count jobs
  paths="$(git submodule status --recursive 2>/dev/null | awk '$1 !~ /^-/ {print $2}')"
  [[ -z "$paths" ]] && return 0
  count="$(printf '%s\n' "$paths" | wc -l | tr -d ' ')"
  jobs="${1:-$count}"
  (( jobs > cap )) && jobs="$cap"
  # status の先頭 '-' は未初期化。fetch できないので除外済み（clone は --init に任せる）。
  printf '%s\n' "$paths" \
    | xargs -P "$jobs" -I{} bash -c \
        'git -C "$1" fetch --quiet --prune origin 2>/dev/null || echo "  ⚠ fetch 失敗（スキップ）: $1" >&2' _ {}
}

# 未初期化（git submodule status が '-' 始まり）の top-level サブモジュールだけを clone する。
#
# なぜ必要か:
#   .gitmodules にリポジトリが追加されたとき、既存 clone では make sync を回しても未初期化のままで
#   「未取得（make init して）」になる。make init は初期化済みのサブモジュールにも update を掛けて
#   記録コミットへ checkout し直す（作業ブランチが外れる）ので、日常の sync では新規分だけを取る。
#   clone は記録コミットへ detached で置かれるが、直後の ws_sync_update が既定ブランチへ乗せる。
ws_init_missing() {
  local paths
  paths="$(git submodule status 2>/dev/null | awk '$1 ~ /^-/ {print $2}')"
  [[ -z "$paths" ]] && return 0
  printf '%s\n' "$paths" | sed 's/^/  📥 未取得を clone: /'
  # shellcheck disable=SC2086
  git submodule update --init --recursive --jobs "${SYNC_JOBS:-16}" -- $paths
}

# ネストした submodule を「親が記録している値」へ揃える。
#
# なぜ必要か:
#   top-level を新しいコミットへ進めると、その中のネスト submodule（
#   など）の記録値も変わる。ネストを記録値へ戻さないと、親サブモジュール
#   自身の作業ツリーが -dirty になる。workspace 側は ignore=all で見えないが、各サブモジュールの
#   中で作業する人には邪魔なので揃えておく。--remote は付けない（ネストを勝手に先端へ動かさない）。
ws_pin_nested() {
  git submodule foreach --quiet \
    'git submodule update --init --recursive >/dev/null 2>&1 || true'
}

# top-level サブモジュールの path 一覧（.gitmodules 由来。未初期化も含む）。
ws_toplevel_paths() {
  git config -f .gitmodules --get-regexp '\.path$' 2>/dev/null | awk '{print $2}'
}

# path から .gitmodules に記録された既定ブランチを引く（無ければ空）。
ws_configured_branch() {
  local path="$1" key name
  key="$(git config -f .gitmodules --get-regexp '\.path$' 2>/dev/null | awk -v p="$path" '$2==p{print $1; exit}')"
  [[ -z "$key" ]] && return 0
  name="${key#submodule.}"; name="${name%.path}"
  git config -f .gitmodules --get "submodule.${name}.branch" 2>/dev/null || true
}

# サブモジュールの「既定ブランチ」を決める。
#   .gitmodules の branch → origin/HEAD の順で解決（どちらも無ければ空 → 呼び出し側が main）。
ws_default_branch() {
  local dir="$1" path="$2" br
  br="$(ws_configured_branch "$path")"
  if [[ -n "$br" ]]; then echo "$br"; return; fi
  git -C "$dir" symbolic-ref --quiet --short refs/remotes/origin/HEAD 2>/dev/null \
    | sed 's#^origin/##' || true
}

# 指定ブランチへ checkout して origin まで ff する（sync 更新の下請け）。
#   checkout も ff もできなければ非 0 を返す（呼び出し側が警告を出す）。
#   $1: サブモジュール dir  $2: ブランチ名
ws_checkout_branch_latest() {
  local dir="$1" br="$2"
  git -C "$dir" checkout -q "$br" 2>/dev/null \
    || git -C "$dir" checkout -q -b "$br" --track "origin/$br" 2>/dev/null || return 1
  git -C "$dir" merge --ff-only -q "origin/$br" 2>/dev/null
}

# origin に無い（死んだ）ブランチの「マージ先」を探して echo する（見つからなければ空）。
#   1) HEAD を丸ごと含む origin ブランチ = マージコミットでの取り込みを検出。
#      first-parent 直系に HEAD が乗るブランチ（HEAD から切られた子）はマージ先ではないので除外。
#      既定ブランチ以外を優先し、複数あれば HEAD に最も近い（先行コミット最少の）ものを選ぶ。
#   2) squash マージは履歴に痕跡が残らないため、gh があれば
#      「head が現 HEAD と一致する merged PR」の base ブランチを引く（gh 不在/未認証なら諦める）。
#   $1: dir  $2: 現在ブランチ名  $3: 既定ブランチ名
ws_merge_destination() {
  local dir="$1" cur="$2" def="$3" b ahead head base
  local best="" best_ahead=0 def_contains=""
  head="$(git -C "$dir" rev-parse --verify --quiet HEAD 2>/dev/null)" || return 0
  while IFS= read -r b; do
    [[ "$b" == "origin" || "$b" == "origin/HEAD" || "$b" == "origin/$cur" ]] && continue
    if [[ "$b" == "origin/$def" ]]; then def_contains=1; continue; fi
    if git -C "$dir" rev-list --first-parent "$b" --not "${head}^@" 2>/dev/null | grep -qx "$head"; then
      continue
    fi
    ahead="$(git -C "$dir" rev-list --count "HEAD..$b" 2>/dev/null)" || continue
    if [[ -z "$best" ]] || (( ahead < best_ahead )); then best="$b"; best_ahead="$ahead"; fi
  done < <(git -C "$dir" for-each-ref 'refs/remotes/origin' --contains HEAD --format='%(refname:short)' 2>/dev/null)
  [[ -n "$best" ]] && { echo "$best"; return; }
  [[ -n "$def_contains" ]] && { echo "origin/$def"; return; }
  command -v gh >/dev/null 2>&1 || return 0
  base="$(cd "$dir" && gh pr list --head "$cur" --state merged --limit 10 \
            --json headRefOid,baseRefName \
            --jq "[.[] | select(.headRefOid==\"$head\")][0].baseRefName // empty" 2>/dev/null)" || return 0
  [[ -z "$base" || "$base" == "$cur" ]] && return 0
  git -C "$dir" rev-parse --verify --quiet "origin/$base" >/dev/null || return 0
  echo "origin/$base"
}

# HEAD の「最も近い親ブランチ」を origin 上から探して echo する（見つからなければ空）。
#   git はブランチの親子関係を記録しないため、「HEAD との分岐点（merge-base）が最も新しい
#   origin ブランチ」を親とみなすヒューリスティックで判定する。
#   分岐点が同点の場合は既定ブランチを親とみなす。自分自身（origin/<現在ブランチ>）は除外。
#
#   HEAD を丸ごと含むブランチ（分岐点 = HEAD）は、first-parent 直系に HEAD が乗っているか
#   どうかで親子を区別する:
#     - 直系に乗っている   → HEAD から切られた子ブランチ（or ff で取り込んだ親 = 区別不能）→ 除外
#     - 第 2 親側から取り込み → 自分をマージバックした親ブランチ → 親候補として残す
#   ただし既定ブランチはこの子判定をしない（既定ブランチが作業ブランチの子であることは
#   あり得ず、コミット 0 個のブランチで既定ブランチが子と誤判定される退行を防ぐため）。
#
#   高速化: 全ブランチに merge-base を回すと大きいリポで数秒かかるため、まず既定ブランチとの
#   分岐点を求め、「先端がその分岐点より古いブランチ」を候補から外す（そのようなブランチの
#   分岐点が既定ブランチとの分岐点より新しくなることはない）。rebase 等による時刻の逆転に
#   備えて 1 日のマージンを取る。
#   $1: dir  $2: 現在ブランチ名  $3: 既定ブランチ名
ws_nearest_parent_branch() {
  local dir="$1" cur="$2" def="$3" b ts mb head best="" best_mb="" cutoff=0
  head="$(git -C "$dir" rev-parse --verify --quiet HEAD 2>/dev/null)" || return 0
  if best_mb="$(git -C "$dir" merge-base HEAD "origin/$def" 2>/dev/null)"; then
    best="origin/$def"
    cutoff="$(git -C "$dir" show -s --format=%ct "$best_mb" 2>/dev/null || echo 0)"
    cutoff=$(( cutoff - 86400 ))
  fi
  while read -r ts b; do
    [[ "$b" == "origin" || "$b" == "origin/HEAD" || "$b" == "origin/$cur" || "$b" == "origin/$def" ]] && continue
    (( ts < cutoff )) && continue
    mb="$(git -C "$dir" merge-base HEAD "$b" 2>/dev/null)" || continue
    if [[ "$mb" == "$head" ]] \
      && git -C "$dir" rev-list --first-parent "$b" --not "${head}^@" 2>/dev/null | grep -qx "$head"; then
      continue
    fi
    if [[ -z "$best" ]]; then
      best="$b"; best_mb="$mb"
    elif [[ "$mb" == "$best_mb" ]]; then
      :  # 分岐点が同点なら現在の best（既定ブランチ優先）を維持
    elif git -C "$dir" merge-base --is-ancestor "$best_mb" "$mb" 2>/dev/null; then
      best="$b"; best_mb="$mb"
    fi
  done < <(git -C "$dir" for-each-ref 'refs/remotes/origin' --format='%(committerdate:unix) %(refname:short)' 2>/dev/null)
  echo "$best"
}

# 親ブランチより HEAD が遅れていれば警告を出す（取り込みは自動でしない）。
#   作業ブランチでは「最も近い親ブランチ」（分岐元。origin 上で分岐点が最も新しいブランチ）と比較し、
#   既定ブランチ上や detached では origin の既定ブランチと比較する。
#   $1: dir  $2: path  $3: 既定ブランチ名  $4: 現在ブランチ名（detached なら空）
ws_warn_behind_parent() {
  local dir="$1" path="$2" def="$3" cur="$4" parent behind
  local ylw=$'\033[33m' rst=$'\033[0m'
  if [[ -n "$cur" && "$cur" != "$def" ]]; then
    parent="$(ws_nearest_parent_branch "$dir" "$cur" "$def")"
  else
    git -C "$dir" rev-parse --verify --quiet "origin/$def" >/dev/null && parent="origin/$def" || parent=""
  fi
  [[ -z "$parent" ]] && return 0
  behind="$(git -C "$dir" rev-list --count "HEAD..$parent" 2>/dev/null || echo 0)"
  (( behind > 0 )) || return 0
  if [[ -n "$cur" && "$cur" != "$def" ]]; then
    echo "  ${ylw}⚠ $path: $cur は ${parent#origin/} より $behind コミット遅れ → 必要なら merge/rebase を${rst}"
  else
    echo "  ${ylw}⚠ $path: $def より $behind コミット遅れ${rst}"
  fi
}

# 1 つのサブモジュールを sync 規則で最新化する。
#   規則: 「リモートで生きているブランチなら ff で追従、死んでいれば最新の既定ブランチへ」。
#   submodule ポインタは動かさない。状態別に 1 行レポートを出す。
#     - 未コミット変更あり → 触らずスキップ（作業を壊さない。親ブランチより遅れていれば警告も）
#     - ブランチ上 & origin に同名あり → merge --ff-only（PR 進行中・共有ブランチ。分岐時は警告のみ。
#                                        親ブランチより遅れていれば警告も）
#     - ブランチ上 & origin に同名なし → マージ先が分かればマージ先へ、分からなければ
#                                        既定ブランチへ切り替えて最新化（マージ済み残骸の掃除）
#     - detached HEAD      → 既定ブランチへ切り替えて最新化（初期状態の正常化）
#   $1: サブモジュール path
ws_sync_update() {
  local path="$1" dir="$1" def cur dest
  local grn=$'\033[32m' ylw=$'\033[33m' rst=$'\033[0m'

  if [[ ! -e "$dir/.git" ]]; then
    echo "  ${ylw}⚠ 未取得（make init して）: $path${rst}"; return
  fi

  def="$(ws_default_branch "$dir" "$path")"; def="${def:-main}"
  cur="$(git -C "$dir" symbolic-ref --quiet --short HEAD 2>/dev/null || true)"

  if [[ -n "$(git -C "$dir" status --porcelain 2>/dev/null)" ]]; then
    echo "  ${ylw}⚠ $path: 作業中の変更あり → スキップ${rst}"
    ws_warn_behind_parent "$dir" "$path" "$def" "$cur"
    return
  fi

  if [[ -z "$cur" ]]; then
    if ws_checkout_branch_latest "$dir" "$def"; then
      echo "  ${grn}✓ $path: detached → $def を最新化${rst}"
    else
      echo "  ${ylw}⚠ $path: detached → $def へ乗せられず（origin/$def と分岐?）→ 手動確認を${rst}"
    fi
  elif git -C "$dir" rev-parse --verify --quiet "origin/$cur" >/dev/null; then
    if git -C "$dir" merge --ff-only -q "origin/$cur" 2>/dev/null; then
      echo "  ${grn}✓ $path: $cur を ff${rst}"
      ws_warn_behind_parent "$dir" "$path" "$def" "$cur"
    else
      echo "  ${ylw}⚠ $path: $cur は ff 不可（origin と分岐）→ 手動で pull/rebase を${rst}"
    fi
  elif [[ "$cur" == "$def" ]]; then
    echo "  ${ylw}⚠ $path: origin/$def が見つからない（fetch 失敗?）→ 触らず${rst}"
  else
    dest="$(ws_merge_destination "$dir" "$cur" "$def")"; dest="${dest#origin/}"
    if [[ -n "$dest" ]]; then
      if ws_checkout_branch_latest "$dir" "$dest"; then
        echo "  ${ylw}⚠ $path: $cur は $dest にマージ済み → $dest へ切り替えて最新化${rst}"
        if [[ "$dest" != "$def" ]]; then
          ws_warn_behind_parent "$dir" "$path" "$def" "$dest"
        fi
      else
        echo "  ${ylw}⚠ $path: $cur → $dest へ切り替えられず → 手動確認を${rst}"
      fi
    elif ws_checkout_branch_latest "$dir" "$def"; then
      echo "  ${ylw}⚠ $path: $cur は origin に無い（マージ済み?）→ $def へ切り替えて最新化${rst}"
    else
      echo "  ${ylw}⚠ $path: $cur → $def へ切り替えられず → 手動確認を${rst}"
    fi
  fi
}

# 1 つのサブモジュールを「既定ブランチの最新」へ戻す（make reset の下請け）。
#   sync と違い、生きている作業ブランチも維持せず既定ブランチへ切り替える。
#   未コミットの変更は stash へ退避してから移動する（捨てない。復帰は
#   元ブランチへ戻って git stash pop）。stash した数は WS_RESET_STASHED に積む。
#   $1: サブモジュール path
ws_reset_update() {
  local path="$1" dir="$1" def cur before after stashed=""
  local grn=$'\033[32m' ylw=$'\033[33m' rst=$'\033[0m'

  if [[ ! -e "$dir/.git" ]]; then
    echo "  ${ylw}⚠ 未取得（make init して）: $path${rst}"; return
  fi

  def="$(ws_default_branch "$dir" "$path")"; def="${def:-main}"
  cur="$(git -C "$dir" symbolic-ref --quiet --short HEAD 2>/dev/null || true)"

  if ! git -C "$dir" rev-parse --verify --quiet "origin/$def" >/dev/null; then
    echo "  ${ylw}⚠ $path: origin/$def が見つからない（fetch 失敗?）→ 触らず${rst}"
    return
  fi

  if [[ -n "$(git -C "$dir" status --porcelain 2>/dev/null)" ]]; then
    # refs/stash の前後比較で「実際に退避されたか」を判定する
    # （stash push は退避するものが無くても exit 0 を返すため）。
    before="$(git -C "$dir" rev-parse --quiet --verify refs/stash 2>/dev/null || true)"
    git -C "$dir" stash push --include-untracked --quiet \
      -m "make reset: ${cur:-detached} から退避" >/dev/null 2>&1 || true
    after="$(git -C "$dir" rev-parse --quiet --verify refs/stash 2>/dev/null || true)"
    if [[ -n "$after" && "$after" != "$before" ]]; then
      stashed=1
      WS_RESET_STASHED=$(( ${WS_RESET_STASHED:-0} + 1 ))
    fi
  fi

  if ! ws_checkout_branch_latest "$dir" "$def"; then
    if [[ -n "$stashed" ]]; then
      echo "  ${ylw}⚠ $path: 変更は stash 退避したが $def へ切り替え/ff できず → 手動確認を（戻す: git -C $path stash pop）${rst}"
    else
      echo "  ${ylw}⚠ $path: $def へ切り替え/ff できず（origin/$def と分岐? stash できない変更?）→ 手動確認を${rst}"
    fi
    return
  fi

  if [[ -n "$stashed" ]]; then
    echo "  ${grn}✓ $path: ${cur:-detached} の変更を stash 退避 → $def を最新化${rst}"
  elif [[ -z "$cur" ]]; then
    echo "  ${grn}✓ $path: detached → $def を最新化${rst}"
  elif [[ "$cur" == "$def" ]]; then
    echo "  ${grn}✓ $path: $def を最新化${rst}"
  else
    echo "  ${grn}✓ $path: $cur → $def へ切り替えて最新化${rst}"
  fi
}

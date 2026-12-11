# ナレッジ索引

コードから読み取れない知見・運用上の落とし穴・判断の背景を置きます。
追加するときは [_template.md](_template.md) をコピーし、この索引に 1 行足してください。

| ファイル | 内容 |
|---|---|
| [agy-claude-dual-support.md](agy-claude-dual-support.md) | Claude Code と agy の両方で同じルール・スキルを効かせる仕組みと落とし穴 |
| [n8n-home-lan-isolation.md](n8n-home-lan-isolation.md) | n8n-home の LAN 隔離方針（Proxmox Firewall + Tailscale ACL）と mp0 のバックアップ・再構築の落とし穴 |
| [agent-canvas-automations.md](agent-canvas-automations.md) | Agent Canvas による自動 PR レビューと `!openhands` コマンド応答の仕組み・対象リポ連動 |
| [submodule-ignore-all-git-add.md](submodule-ignore-all-git-add.md) | `ignore = all` でも `git add -A` で submodule ポインタが混入する落とし穴と対処 |
| [container-git-auth.md](container-git-auth.md) | コンテナでの git 認証を `make auth` で永続化する理由と、テストの落とし穴 |

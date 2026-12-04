# n8n-home（自宅 Proxmox LXC）の LAN 隔離方針とデータ保持の落とし穴

- 対象リポ: `repos/n8n-ops`, `repos/u-rei-infra`
- 記録日: 2026-12-04

## 要点

- 公開する n8n-home から自宅 LAN への到達は、Cloudflare Access ではなく **LXC の Proxmox Firewall（コンテナのファイアウォール）で遮断する**（ユーザー判断）。
- tailnet 経由の通信は Firewall を素通りするため、tailnet 内の隔離は Tailscale ACL（`u-rei-infra`）が担う。`tag:n8n-home-server` は既存 `acls` の `src` に含めない方針を推奨済み。
- Proxmox の Mount Point（mp）は `backup=1` を付けないと vzdump の対象外で、`pct destroy` すると一緒に削除される。

## 背景

- PR kuchida1981/n8n-ops#122（OpenSpec `add-n8n-home`）の計画レビューで判明。
- n8n は Code / HTTP Request ノードで任意処理ができるため、自宅 LAN（NAS・ルーター・Proxmox UI `:8006`）に置くと GCP 本番より被害範囲が広い。

## 対処・使い方

- CT 単位の Firewall は、Datacenter レベルの Firewall を有効にしないと効かない。Datacenter の Firewall を有効にするとホストの Input ポリシーにも影響するので、運用端末から `:8006` / `:22` に入れなくならないか確認する。
- Output のポリシー: RFC1918 と ULA は拒否する。デフォルトゲートウェイ・DNS、Tailscale（UDP 41641 / DERP の HTTPS）は許可する。
- mp0 は `backup=1` を付けて作る。OS を作り直すときは、新しい CT を作ってから `pct move-volume <旧VMID> mp0 --target-vmid <新VMID> --target-volume mp0` でボリュームを移し、最後に旧 CT を破棄する。

# Ops server — Cloudflare Tunnel (e-Rapor)

Ringkasan tunnel yang jalan di server Ubuntu `andre@100.67.171.115`. Salinan
konfigurasi ini disimpan di repo supaya bisa dipulihkan kalau server dipasang
ulang — berkas aslinya tetap di server (path ada di tabel).

| Hostname publik | Tunnel (nama/UUID) | Target lokal | Unit systemd | Config di server |
|---|---|---|---|---|
| `dbappscholl.dreandre.web.id` | `dbappscholl` / `515ba1df-0c96-4034-8f42-a56dce7523b7` | `http://localhost:3000` (backend Express) | `lapor-backend-tunnel` (system) | `~/.cloudflared/config.yml` |
| `api.dreandre.web.id` | `n8n-raport` / `2a769c19-8d32-4c2f-a5c0-68acbbf3da98` | `http://localhost:5678` **hanya `/webhook/raport-*`** | `n8n-tunnel` (user) | `~/n8n/cloudflared/config.yml` |
| `dracin.dreandre.web.id` | `dracin` / `e4d2a589-021f-4704-90df-8b5991635791` | `http://localhost:8080` | `dracin-tunnel` (user) | `~/dracin/cloudflared/config.yml` |
| `monitor.dreandre.web.id` | `monitor` / `bb29f3b7-dc8e-4246-84ef-1f1d5f4afd46` | `~/monitor` service | `monitor-tunnel` (user) | `~/monitor/cloudflared/config.yml` |
| `spp.dreandre.web.id` | `spp` / `7e86da15-648a-4511-8817-07f65b75dda7` | `~/spp` service | `spp-tunnel` (user) + cadangan (system) | `~/spp/cloudflared/config.yml` |

## Catatan penting

- **n8n TIDAK boleh dibuka penuh ke internet** — itu panel kontrol server.
  Yang dibuka hanya jalur webhook raport, lewat aturan `path` (lihat
  `tunnel-n8n.yml`). Kalau aturan ini hilang dan diganti `http_status:404`
  saja, fitur AI di app mati dengan pesan
  `Gagal generate AI: Webhook tidak aktif (404)` walau n8n sehat.
- Perintah berguna:
  ```
  systemctl --user restart n8n-tunnel        # api.dreandre.web.id
  sudo systemctl restart lapor-backend-tunnel # dbappscholl.dreandre.web.id
  cloudflared tunnel list                     # daftar tunnel + koneksi
  ```
- Webhook raport tetap wajib header `X-API-Token` (header auth di n8n).
  Token ada di `~/n8n/bridge/webhook_token.txt` (server) dan di app
  `lib/config/secrets.dart` (JANGAN dicetak ke log/chat).
- Verifikasi cepat: `curl -o /dev/null -w '%{http_code}' -X POST
  https://api.dreandre.web.id/webhook/raport-narasi` → **403** (jalur tembus,
  butuh token); `https://api.dreandre.web.id/` → **404** (UI tetap tertutup).

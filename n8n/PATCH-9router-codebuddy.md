# PATCH 9router: CodeBuddy "conversation id missing" (error 11128)

## Masalah
Mulai 15 Okt 2026, gateway internasional codebuddy.ai menambah **channel verification**.
Setiap request tanpa header `X-Conversation-*` (yang dikirim official IDE) DITOLAK:
```
HTTP 400 {"code":11128,"msg":"conversation id missing",
 "displayTips":{"en":"This call failed channel verification, possibly
 because it was not sent from an official client."}}
```
Semua model `cbai/*` gagal 100%. Ini bug upstream, sudah dilaporkan (9router issue #4892)
dan DIPERBAIKI di commit `cd256db` (belum masuk rilis 0.5.104).

## Fix (patch lokal, tahan sampai upgrade rilis)
File: `~/.npm-global/lib/node_modules/9router/app/.next-cli-build/server/chunks/5330.js`
Cari class `extends d.L{constructor(){super("codebuddy-intl")}` lalu tambahkan
method `buildHeaders` yang mengirim 3 header:
- `X-Conversation-ID`
- `X-Conversation-Request-ID`
- `X-Conversation-Message-ID`
(nilai = UUID v4 acak per request; upstream hanya pakai sebagai penanda channel,
tidak menyimpan histori — jadi UUID baru tiap request aman.)

Backup asli: `5330.js.bak-cb`
Setelah patch: `systemctl --user restart 9router`

## Verifikasi
```
curl -s http://127.0.0.1:20128/v1/chat/completions \
 -H "Authorization: Bearer $(cat ~/n8n/bridge/router_key.txt)" \
 -d '{"model":"cbai/deepseek-v4.1-flash","messages":[{"role":"user","content":"hi"}]}'
# -> HTTP 200, SSE normal
```

## CATATAN: nama model
Di 9router, provider `codebuddy-intl` ber-alias **`cbai`**.
Nama model yang BENAR: **`cbai/deepseek-v4.1-flash`**
(bukan `codebuddy/deepseek-v4.1-flash` -> "No active credentials").

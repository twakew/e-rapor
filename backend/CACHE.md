# Cache — cara kerja & cara mengatur

## Ringkas

Backend ini punya tiga lapis percepatan, semuanya tanpa dependensi eksternal
(tidak perlu Redis):

| Lapis | Apa | Di mana |
|---|---|---|
| 1 | gzip + ETag | `server.js` |
| 2 | Cache in-memory TTL | `lib/cache.js` + `routes/api.js` |
| 3 | Index Postgres | `db/indexes.sql` |

---

## 1. gzip + ETag (`server.js`)

```js
app.use(compression({ threshold: 1024 }));
app.set('etag', 'strong');
```

- Response >1 KB dikompres. JSON daftar siswa/guru turun ~80%.
- ETag membuat response identik dibalas `304 Not Modified` tanpa body,
  jadi HP tidak mengunduh ulang daftar yang tidak berubah.

Tidak perlu konfigurasi apa pun. Kalau mau mematikan sementara:
set `compression` jadi komentar, atau kirim header `Accept-Encoding: identity`.

---

## 2. Cache in-memory (`lib/cache.js`)

Antarmuka: `get`, `set`, `wrap`, `del`, `delPrefix`, `clear`, `size`, `snapshot`.

Pemakaian normal:

```js
const cache = require('../lib/cache');

const data = await cache.wrap('kunci:unik', 5 * 60 * 1000, () =>
  db.query('SELECT ...')
);
```

- `wrap(kunci, ttlMs, fn)` → ambil dari cache; kalau tidak ada, jalankan `fn()`
  lalu simpan. **Error tidak di-cache**, jadi kegagalan sesaat tidak menempel.
- Batas 500 entri (LRU kasar). Kalau penuh, entri tertua dibuang.

### Tabel yang di-cache

| Tabel | TTL | Alasan |
|---|---|---|
| `school_data` | 30 menit | 1 baris, praktis statis |
| `teachers` | 5 menit | jarang berubah |
| `classes` | 5 menit | jarang berubah |
| `students` | 2 menit | sering diedit saat tahun ajaran baru |
| `profiles` | 2 menit | ikut berubah saat edit akun |
| `documentation` | 2 menit | — |
| `announcements` | 1 menit | harus cepat tampil |
| **`attendance`** | **tidak di-cache** | berubah harian, data per-siswa |
| **`assessments`** | **tidak di-cache** | input nilai, data per-siswa |

### RPC yang di-cache

- `get_public_teachers` — 5 menit
- `get_student_stats_summary` — 2 menit
- `teachers:photo-map` (dipakai `attachProfilePhotos`) — 5 menit

### Invalidasi

Dua mekanisme, keduanya membuang **seluruh** cache (bukan per-tabel):

1. **Middleware otomatis** — setiap `POST`/`PUT`/`DELETE` yang berhasil
   (status < 400) membuang cache. Path `/rpc/` dikecualikan karena banyak RPC
   read-only memakai POST.
2. **Manual di RPC penulis** — `invalidateAll()` dipanggil di:
   `publish_rapor`, `naik_kelas`, `luluskan`, `verify_user_by_admin`,
   `delete_user_by_admin`, `set_student_password`.

> ⚠️ Kalau menambah RPC baru yang **menulis** data, wajib panggil
> `invalidateAll('nama_rpc')` sebelum `res.json(...)`. Kalau lupa, data bisa
> basi sampai TTL habis.

### Kenapa borongan, bukan per-tabel?

Satu aksi bisnis sering menyentuh banyak tabel (mis. `naik_kelas` mengubah
`students` + `classes` + `profiles`). Membuang semuanya dijamin benar; biaya
isi-ulang kecil karena query sudah ter-index.

### Debug

```bash
CACHE_DEBUG=1 node server.js
```

Akan mencetak `[cache] clear N entri (POST /api/students)` setiap invalidasi.

---

## 3. Index Postgres (`db/indexes.sql`)

```bash
psql -U postgres -d <DB_NAME> -f db/indexes.sql
```

Aman dijalankan berulang (semua `IF NOT EXISTS`). Isinya index untuk:

- `created_at DESC` di semua tabel yang diurutkan (GET generik)
- `students ("class", rombel)`, `students (batch, "class", rombel)`, `students (status)`
- `teachers (name)`
- `attendance (student_id, date DESC)`, `assessments (student_id)`
- `users (email)`

Tanpa index, cache hanya menunda masalah — query pertama tetap lambat.

---

## Tes

```bash
node test_cache.js            # cache dasar: hit, TTL, invalidasi, isolasi peran (6/6)
node test_cache_write.js      # RPC penulis membuang cache (3/3)
```

Dua di atas tidak butuh Postgres (db di-stub), jadi bisa jalan di mana saja.

Tes terhadap **API sungguhan + database live** (read-only, kecuali satu
announcement probe yang langsung dihapus):

```bash
# 1. jalankan server di port lain pakai .env live
PORT=3999 node server.js

# 2. di terminal lain
node test_api_live.js         # GET berulang: cache menghemat waktu (3/3)
node test_api_invalidate.js   # tulis -> cache dibuang -> terisi lagi (4/4)
```

### Hasil pengukuran nyata (46 siswa, 8 guru, DB live)

| Endpoint | Request ke-1 | Ke-2 (cache) | Ke-3 (cache) |
|---|---|---|---|
| `/api/teachers` | 167.9 ms | **4.4 ms** | 4.3 ms |
| `/api/students` | 30.4 ms | **7.7 ms** | 6.5 ms |
| `/api/classes` | 8.9 ms | **4.4 ms** | 5.5 ms |

Invalidasi terbukti bekerja:

```
GET teachers (cache)        3.0 ms
POST /api/announcements     201
GET teachers (cache dibuang) 137.1 ms   <- query ulang ke DB
GET teachers (cache lagi)     2.3 ms
```

Response `/api/students` 35.837 B terkirim sebagai **gzip**.


---

## Kalau nanti pindah ke multi-proses / cluster

Cache in-memory **tidak konsisten** antar-worker: worker A bisa punya data
lama sementara worker B sudah invalidasi. Kalau `pm2 start` diubah ke mode
`cluster`, ganti isi `lib/cache.js` dengan implementasi Redis (ioredis).
Antarmuka `get/set/wrap/del/delPrefix` sengaja dibuat sama supaya
`routes/api.js` tidak perlu diubah.

Saat ini backend jalan 1 proses (fork), jadi in-memory sudah tepat.

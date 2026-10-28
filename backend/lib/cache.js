// lib/cache.js — cache in-memory dengan TTL + batas ukuran.
//
// Kenapa in-memory, bukan Redis:
//   Backend ini jalan 1 proses (PM2 fork, bukan cluster). Cache per-proses
//   sudah cukup dan tidak menambah titik gagal baru. Kalau nanti pindah ke
//   cluster/lebih dari 1 instance, ganti isi modul ini dengan ioredis —
//   antarmuka (get/set/wrap/del/delPrefix) sengaja dibuat sama supaya
//   pemanggilnya tidak perlu diubah.
//
// Kenapa TTL, bukan cache abadi:
//   Data sekolah berubah (edit siswa, ganti wali kelas, publish rapor).
//   TTL pendek = data basi paling lama beberapa menit, tanpa perlu invalidasi
//   sempurna di setiap jalur tulis.
//
// PENTING: cache TIDAK boleh dipakai untuk data per-siswa yang sensitif
// (attendance, assessments, nilai) — kuncinya harus selalu menyertakan
// identitas pemilik data, dan risikonya lebih besar daripada untungnya.

const DEFAULT_TTL_MS = 60 * 1000;
const MAX_ENTRIES = 500;

const store = new Map(); // key -> { val, exp }
const stats = { hit: 0, miss: 0 };

function now() {
  return Date.now();
}

function get(key) {
  const e = store.get(key);
  if (!e) {
    stats.miss++;
    return undefined;
  }
  if (now() > e.exp) {
    store.delete(key);
    stats.miss++;
    return undefined;
  }
  // Sentuh ulang supaya urutan Map mendekati LRU (yang paling lama tidak
  // dipakai ada di depan dan dibuang lebih dulu saat penuh).
  store.delete(key);
  store.set(key, e);
  stats.hit++;
  return e.val;
}

function set(key, val, ttlMs = DEFAULT_TTL_MS) {
  if (store.size >= MAX_ENTRIES) {
    // Buang entri tertua (Map menjaga urutan penyisipan).
    const oldest = store.keys().next().value;
    if (oldest !== undefined) store.delete(oldest);
  }
  store.set(key, { val, exp: now() + ttlMs });
  return val;
}

/**
 * Ambil dari cache; kalau tidak ada, jalankan fn() lalu simpan hasilnya.
 * Kalau fn() melempar error, error diteruskan dan TIDAK di-cache — supaya
 * kegagalan sesaat tidak "menempel" selama TTL.
 */
async function wrap(key, ttlMs, fn) {
  const hit = get(key);
  if (hit !== undefined) return hit;
  const val = await fn();
  return set(key, val, ttlMs);
}

function del(key) {
  store.delete(key);
}

/** Hapus semua entri yang kuncinya diawali `prefix` (dipakai saat tabel berubah). */
function delPrefix(prefix) {
  let n = 0;
  for (const k of store.keys()) {
    if (k.startsWith(prefix)) {
      store.delete(k);
      n++;
    }
  }
  return n;
}

function clear() {
  store.clear();
}

function size() {
  return store.size;
}

function snapshot() {
  return { size: store.size, max: MAX_ENTRIES, ...stats };
}

module.exports = { get, set, wrap, del, delPrefix, clear, size, snapshot, DEFAULT_TTL_MS };

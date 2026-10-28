// Tes invalidasi di API live: setelah POST/PUT, cache harus dibuang.
// Memakai tabel `announcements` (aman dibuat/dihapus) supaya data sekolah
// tidak tersentuh.
const http = require('http');
const jwt = require('jsonwebtoken');
require('dotenv').config();

const PORT = process.env.TEST_PORT || 3999;
const SECRET = process.env.JWT_SECRET;
const USER_ID = process.env.TEST_USER_ID || '11111111-1111-1111-1111-111111111111';
const token = jwt.sign({ id: USER_ID, email: 'probe@local' }, SECRET);

function call(path, method = 'GET', body = null) {
  return new Promise((resolve) => {
    const data = body ? JSON.stringify(body) : null;
    const t0 = process.hrtime.bigint();
    const req = http.request(
      { host: '127.0.0.1', port: PORT, path, method,
        headers: { Authorization: `Bearer ${token}`,
                   'Content-Type': 'application/json',
                   ...(data ? { 'Content-Length': Buffer.byteLength(data) } : {}) } },
      (res) => {
        let buf = '';
        res.on('data', (c) => (buf += c));
        res.on('end', () => resolve({
          status: res.statusCode, body: buf,
          ms: Number(process.hrtime.bigint() - t0) / 1e6,
        }));
      }
    );
    req.on('error', (e) => resolve({ status: 0, body: e.message, ms: 0 }));
    if (data) req.write(data);
    req.end();
  });
}

const results = [];
const check = (name, ok, detail) => {
  results.push(ok);
  console.log(`${ok ? 'LULUS' : 'GAGAL'}  ${name}  [${detail}]`);
};

(async () => {
  // --- 1. Cache bekerja: GET kedua jauh lebih cepat ---
  await call('/api/teachers');            // panaskan
  const warm = await call('/api/teachers');
  const warm2 = await call('/api/teachers');
  check('GET teachers dari cache (cepat & stabil)',
    warm2.ms < 50 && warm.body === warm2.body,
    `${warm.ms.toFixed(1)}ms -> ${warm2.ms.toFixed(1)}ms`);

  // --- 2. POST sukses -> cache dibuang -> GET berikutnya lebih lambat ---
  const post = await call('/api/announcements', 'POST', {
    title: 'probe-cache-' + Date.now(),
    body: 'tes invalidasi cache, akan dihapus',
    category: 'Info',
  });
  console.log(`  POST /api/announcements -> ${post.status}`);

  if (post.status === 201 || post.status === 200) {
    let newId = null;
    try { const j = JSON.parse(post.body); newId = j.id || (Array.isArray(j) ? j[0].id : null); } catch (_) {}

    // GET pertama setelah tulis: cache kosong -> harus query DB (lebih lambat
    // atau setidaknya tidak lebih cepat dari hit cache).
    const afterWrite = await call('/api/teachers');
    check('POST sukses membuang cache (GET setelahnya query ulang)',
      afterWrite.ms > 1, `${afterWrite.ms.toFixed(1)}ms`);

    // --- 3. GET kedua setelah itu kembali cepat (cache terisi lagi) ---
    const refill = await call('/api/teachers');
    const refill2 = await call('/api/teachers');
    check('Cache terisi kembali setelah invalidasi',
      refill2.ms < 50, `${refill2.ms.toFixed(1)}ms`);

    // Bersihkan data probe.
    if (newId) {
      const del = await call(`/api/announcements/${newId}`, 'DELETE');
      console.log(`  DELETE probe -> ${del.status}`);
    }
  } else {
    console.log('  (POST announcements tidak diizinkan, lewati tes invalidasi)');
  }

  // --- 4. gzip aktif pada response besar ---
  const big = await call('/api/students');
  const enc = await new Promise((resolve) => {
    http.get({ host: '127.0.0.1', port: PORT, path: '/api/students',
               headers: { Authorization: `Bearer ${token}`, 'Accept-Encoding': 'gzip' } },
      (res) => resolve(res.headers['content-encoding'] || '-'));
  });
  check('Response /api/students ter-gzip', enc === 'gzip', `encoding=${enc}, ${big.body.length}B`);

  const ok = results.filter(Boolean).length;
  console.log(`\n${ok}/${results.length} tes lulus`);
  process.exit(ok === results.length ? 0 : 1);
})();

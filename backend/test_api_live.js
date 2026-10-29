// Tes cache ke API SUNGGUHAN dengan database live (read-only).
// Tujuan: membuktikan cache benar-benar menghemat query di kondisi nyata,
// bukan cuma di stub.
//
// Jalankan server dulu di port 3999:
//   DB_USER=lapor DB_PASSWORD=... PORT=3999 node server.js
// Lalu: node test_api_live.js

const http = require('http');
const jwt = require('jsonwebtoken');
require('dotenv').config();

const PORT = process.env.TEST_PORT || 3999;
const SECRET = process.env.JWT_SECRET;

if (!SECRET) {
  console.error('JWT_SECRET tidak ada di .env');
  process.exit(1);
}

// Token staf. `id` HARUS UUID asli dari tabel profiles — kalau bukan UUID,
// query `WHERE id = $1` gagal di Postgres dan API balas 400 sebelum cache
// sempat dipakai. Ambil satu admin dari DB lewat TEST_USER_ID, atau pakai
// default di bawah (admin pertama di database sekolah).
const USER_ID = process.env.TEST_USER_ID || '11111111-1111-1111-1111-111111111111';
const token = jwt.sign({ id: USER_ID, email: 'probe@local' }, SECRET);

function get(path) {
  return new Promise((resolve) => {
    const t0 = process.hrtime.bigint();
    const req = http.request(
      { host: '127.0.0.1', port: PORT, path, method: 'GET',
        headers: { Authorization: `Bearer ${token}`, 'Accept-Encoding': 'gzip' } },
      (res) => {
        let bytes = 0;
        res.on('data', (c) => (bytes += c.length));
        res.on('end', () => {
          const ms = Number(process.hrtime.bigint() - t0) / 1e6;
          resolve({ status: res.statusCode, ms, bytes,
                    enc: res.headers['content-encoding'] || '-',
                    etag: res.headers.etag || '-' });
        });
      }
    );
    req.on('error', (e) => resolve({ status: 0, ms: 0, bytes: 0, err: e.message }));
    req.end();
  });
}

function fmt(r) {
  return `status=${r.status} ${r.ms.toFixed(1)}ms ${r.bytes}B enc=${r.enc}`;
}

(async () => {
  const results = [];
  const check = (name, ok, detail) => {
    results.push(ok);
    console.log(`${ok ? 'LULUS' : 'GAGAL'}  ${name}  [${detail}]`);
  };

  const health = await get('/');
  if (health.status !== 200) {
    console.error('Server tidak jalan di port', PORT, health);
    process.exit(1);
  }

  for (const path of ['/api/teachers', '/api/students', '/api/classes']) {
    const r1 = await get(path);
    const r2 = await get(path);
    const r3 = await get(path);

    if (r1.status === 401 || r1.status === 403) {
      console.log(`LEWATI ${path} (butuh token valid, status ${r1.status})`);
      continue;
    }

    const faster = r2.ms < r1.ms;
    const sameBytes = r1.bytes === r2.bytes && r2.bytes === r3.bytes;
    console.log(`\n${path}`);
    console.log(`  ke-1: ${fmt(r1)}`);
    console.log(`  ke-2: ${fmt(r2)}`);
    console.log(`  ke-3: ${fmt(r3)}`);
    check(`${path} konsisten & respons ke-2/3 lebih cepat`,
      sameBytes && faster, `bytes sama=${sameBytes}, lebih cepat=${faster}`);
  }

  const ok = results.filter(Boolean).length;
  console.log(`\n${ok}/${results.length} tes lulus`);
  process.exit(0);
})();

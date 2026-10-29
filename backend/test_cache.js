// Tes integrasi cache tanpa butuh Postgres sungguhan.
// db.query di-stub supaya kita bisa menghitung berapa kali query DATA
// benar-benar dijalankan — itulah bukti cache bekerja atau tidak.
// Query role (SELECT role FROM profiles) tidak dihitung: itu bagian dari
// autentikasi, bukan data yang di-cache.
process.env.JWT_SECRET = 'test-secret';

const express = require('express');
const jwt = require('jsonwebtoken');
const http = require('http');

let dataQueries = 0;   // query data (yang seharusnya di-cache)
let roleQueries = 0;   // query role (selalu jalan, tidak di-cache)

const stubQuery = async (text) => {
  const sql = String(text).toLowerCase();
  if (sql.includes('from profiles') && sql.includes('role')) {
    roleQueries++;
    return { rows: [{ role: 'Admin', is_verified: true }] };
  }
  if (sql.includes('select role')) {
    roleQueries++;
    return { rows: [{ role: 'Admin', is_verified: true }] };
  }
  dataQueries++;
  return { rows: [{ id: 1, name: 'Budi', created_at: new Date(), role: 'Admin' }] };
};

const dbPath = require.resolve('./db');
require.cache[dbPath] = {
  id: dbPath, filename: dbPath, loaded: true,
  exports: {
    query: stubQuery,
    pool: { connect: async () => ({ query: stubQuery, release() {} }) },
  },
};

const apiRoutes = require('./routes/api');
const cache = require('./lib/cache');

const app = express();
app.use(express.json());
app.use('/api', apiRoutes);

const tokenStaff = jwt.sign({ id: 'u1', email: 'a@b.c' }, 'test-secret');
const tokenSiswa = jwt.sign({ id: 's1', nis: '1001', role: 'User' }, 'test-secret');

function call(server, path, method = 'GET', body = null, token = tokenStaff) {
  return new Promise((resolve) => {
    const data = body ? JSON.stringify(body) : null;
    const r = http.request(
      { host: '127.0.0.1', port: server.address().port, path, method,
        headers: { Authorization: `Bearer ${token}`,
                   'Content-Type': 'application/json',
                   ...(data ? { 'Content-Length': Buffer.byteLength(data) } : {}) } },
      (res) => {
        let buf = '';
        res.on('data', (c) => (buf += c));
        res.on('end', () => resolve({ status: res.statusCode, body: buf }));
      }
    );
    if (data) r.write(data);
    r.end();
  });
}

const results = [];
function check(name, ok, detail) {
  results.push(ok);
  console.log(`${ok ? 'LULUS' : 'GAGAL'}  ${name}${detail ? '  [' + detail + ']' : ''}`);
}

function reset() { cache.clear(); dataQueries = 0; roleQueries = 0; }

(async () => {
  const server = app.listen(0);
  await new Promise((r) => server.once('listening', r));

  // --- 1. GET berulang: query data hanya sekali ---
  reset();
  const r1 = await call(server, '/api/teachers');
  await call(server, '/api/teachers');
  await call(server, '/api/teachers');
  check('GET /api/teachers 3x -> 1 query data', dataQueries === 1,
    `status=${r1.status}, query data=${dataQueries}`);

  // --- 2. Tabel tidak di-cache (attendance): query tiap kali ---
  reset();
  await call(server, '/api/attendance');
  await call(server, '/api/attendance');
  check('GET /api/attendance 2x -> 2 query data (sengaja tidak di-cache)',
    dataQueries === 2, `query data=${dataQueries}`);

  // --- 3. Penulisan sukses membuang cache ---
  reset();
  await call(server, '/api/teachers');
  const before = cache.size();
  const postRes = await call(server, '/api/teachers', 'POST', { name: 'Guru Baru' });
  const after = cache.size();
  check('POST sukses membuang cache', before > 0 && after === 0,
    `POST=${postRes.status}, cache ${before} -> ${after}`);

  // --- 4. Penulisan gagal TIDAK membuang cache ---
  reset();
  await call(server, '/api/teachers');
  const sizeBefore = cache.size();
  const badRes = await call(server, '/api/teachers', 'POST', {});
  const sizeAfter = cache.size();
  check('POST gagal (400) tidak membuang cache',
    badRes.status >= 400 && sizeBefore > 0 && sizeAfter === sizeBefore,
    `POST=${badRes.status}, cache ${sizeBefore} -> ${sizeAfter}`);

  // --- 5. Cache guru terpisah per peran (staf vs siswa) ---
  reset();
  await call(server, '/api/teachers', 'GET', null, tokenStaff);
  await call(server, '/api/teachers', 'GET', null, tokenSiswa);
  check('Cache teachers dipisah per peran (tidak bocor ke siswa)',
    cache.size() === 2, `entri cache=${cache.size()}`);

  // --- 6. RPC publik ter-cache ---
  reset();
  const rpc1 = await call(server, '/api/rpc/get_public_teachers', 'POST', {});
  const rpc2 = await call(server, '/api/rpc/get_public_teachers', 'POST', {});
  const rpcCached = cache.get('rpc:public-teachers') !== undefined;
  check('RPC get_public_teachers ter-cache dan hasilnya konsisten',
    rpc1.status === 200 && rpc2.status === 200 && rpcCached && rpc1.body === rpc2.body,
    `status=${rpc1.status}/${rpc2.status}, cache=${rpcCached}`);

  server.close();
  const ok = results.filter(Boolean).length;
  console.log(`\n${ok}/${results.length} tes lulus`);
  process.exit(ok === results.length ? 0 : 1);
})();

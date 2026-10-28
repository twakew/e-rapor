// Tes tambahan: RPC yang MENULIS harus tetap membuang cache, walaupun
// middleware invalidasi melewati semua path /rpc/.
process.env.JWT_SECRET = 'test-secret';

const express = require('express');
const jwt = require('jsonwebtoken');
const http = require('http');

const stubQuery = async (text) => {
  const sql = String(text).toLowerCase();
  if (sql.includes('role') && sql.includes('profiles')) {
    return { rows: [{ role: 'Admin', is_verified: true }] };
  }
  return { rows: [{ id: 1, name: 'Budi', created_at: new Date() }] };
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

const tk = jwt.sign({ id: 'u1', email: 'a@b.c' }, 'test-secret');

function call(server, path, body) {
  return new Promise((resolve) => {
    const data = JSON.stringify(body || {});
    const r = http.request(
      { host: '127.0.0.1', port: server.address().port, path, method: 'POST',
        headers: { Authorization: `Bearer ${tk}`, 'Content-Type': 'application/json',
                   'Content-Length': Buffer.byteLength(data) } },
      (res) => { let b = ''; res.on('data', (c) => (b += c)); res.on('end', () => resolve({ status: res.statusCode, body: b })); }
    );
    r.write(data); r.end();
  });
}

const results = [];
function check(name, ok, detail) {
  results.push(ok);
  console.log(`${ok ? 'LULUS' : 'GAGAL'}  ${name}${detail ? '  [' + detail + ']' : ''}`);
}

(async () => {
  const server = app.listen(0);
  await new Promise((r) => server.once('listening', r));

  // Isi cache dulu lewat RPC read-only.
  cache.clear();
  await call(server, '/api/rpc/get_public_teachers', {});
  const filled = cache.size();
  check('RPC read-only mengisi cache', filled > 0, `entri=${filled}`);

  // RPC penulis harus mengosongkannya.
  const r = await call(server, '/api/rpc/set_student_password', { p_nis: '1001', p_password: 'rahasia123' });
  const afterWrite = cache.size();
  check('RPC penulis (set_student_password) membuang cache',
    afterWrite === 0, `status=${r.status}, entri ${filled} -> ${afterWrite}`);

  // RPC read-only lagi: harus mengisi cache kembali.
  await call(server, '/api/rpc/get_public_teachers', {});
  const refilled = cache.size();
  check('Cache terisi lagi setelah RPC read-only', refilled > 0, `entri=${refilled}`);

  server.close();
  const ok = results.filter(Boolean).length;
  console.log(`\n${ok}/${results.length} tes lulus`);
  process.exit(ok === results.length ? 0 : 1);
})();

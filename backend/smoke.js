// Smoke test backend — jalankan di server setelah setiap deploy:
//
//   cd ~/lapor-backend && node smoke.js
//
// Kenapa ada: `node --check` hanya memeriksa SINTAKS. Kesalahan seperti
// "ReferenceError: token is not defined" (variabel terhapus saat menyunting)
// lolos dari syntax check dan baru ketahuan saat pengguna gagal login.
// Skrip ini benar-benar memanggil endpoint login + endpoint data.
//
// Semua akun uji dibuat dan dihapus lagi di akhir, jadi tidak meninggalkan
// data. Hanya butuh server sedang jalan di localhost:3000.
const path = require('path');
const DIR = __dirname;
require('dotenv').config({ path: path.join(DIR, '.env') });

const jwt = require('jsonwebtoken');
const bcrypt = require('bcrypt');
const db = require('./db');
const http = require('http');

const EMAIL = 'smoke-test@local';
const PASS = 'SmokeTest123!';

let gagal = 0;
const cek = (kondisi, pesan) => {
  if (!kondisi) gagal++;
  console.log('  ' + (kondisi ? 'LULUS' : 'GAGAL') + '  ' + pesan);
};

function req(method, path_, body, token) {
  return new Promise((resolve) => {
    const data = body ? JSON.stringify(body) : null;
    const headers = {};
    if (data) {
      headers['Content-Type'] = 'application/json';
      headers['Content-Length'] = Buffer.byteLength(data);
    }
    if (token) headers['Authorization'] = 'Bearer ' + token;

    const r = http.request({ host: '127.0.0.1', port: 3000, path: path_, method, headers }, (res) => {
      let out = '';
      res.on('data', (c) => (out += c));
      res.on('end', () => {
        let parsed = null;
        try { parsed = JSON.parse(out); } catch (_) {}
        resolve({ status: res.statusCode, body: parsed, headers: res.headers });
      });
    });
    r.on('error', (e) => resolve({ status: 'ERR', body: null, headers: {}, err: e.message }));
    if (data) r.write(data);
    r.end();
  });
}

(async () => {
  let uid = null;
  try {
    await db.query('DELETE FROM profiles WHERE email = $1', [EMAIL]);
    await db.query('DELETE FROM users WHERE email = $1', [EMAIL]);

    const hash = await bcrypt.hash(PASS, 10);
    const u = await db.query(
      "INSERT INTO users (id, email, password_hash, full_name) VALUES (gen_random_uuid(), $1, $2, 'SMOKE TEST') RETURNING id",
      [EMAIL, hash]
    );
    uid = u.rows[0].id;
    await db.query(
      "INSERT INTO profiles (id, email, full_name, role, is_verified) VALUES ($1, $2, 'SMOKE TEST', 'Guru', true) " +
      "ON CONFLICT (id) DO UPDATE SET role = 'Guru', is_verified = true",
      [uid, EMAIL]
    );

    // 1) login staf
    const login = await req('POST', '/auth/login', { email: EMAIL, password: PASS });
    cek(login.status === 200 && !!(login.body && login.body.token),
        'login staf http=' + login.status + (login.err ? ' ' + login.err : ''));
    if (!login.body || !login.body.token) throw new Error('login tidak mengembalikan token');

    // 2) token sah & berumur wajar (>= 25 hari)
    const claims = jwt.verify(login.body.token, process.env.JWT_SECRET);
    const hari = (claims.exp - claims.iat) / 86400;
    cek(hari >= 25, 'masa berlaku token ' + hari.toFixed(1) + ' hari');

    // 3) token bisa dipakai
    const data = await req('GET', '/api/school_data', null, login.body.token);
    cek(data.status === 200, 'akses /api/school_data http=' + data.status);

    // 4) password salah ditolak 401 (bukan 500)
    const salah = await req('POST', '/auth/login', { email: EMAIL, password: 'jelas-salah' });
    cek(salah.status === 401, 'password salah http=' + salah.status);

    // 5) ubah role (Admin wajib) — Guru harus ditolak
    const role = await req('POST', '/api/rpc/change_user_role',
      { target_user_id: uid, new_role: 'Admin' }, login.body.token);
    cek(role.status === 403, 'guru ubah role ditolak http=' + role.status);

    // 6) tanpa token ditolak
    const anon = await req('GET', '/api/school_data');
    cek(anon.status === 403, 'tanpa token http=' + anon.status);
  } catch (e) {
    gagal++;
    console.log('  GAGAL  ' + e.message);
  } finally {
    try {
      if (uid) {
        await db.query('DELETE FROM profiles WHERE id = $1', [uid]);
        await db.query('DELETE FROM users WHERE id = $1', [uid]);
      }
    } catch (_) {}
    console.log(gagal === 0 ? '\n  SEMUA LULUS' : '\n  ' + gagal + ' GAGAL');
    process.exit(gagal === 0 ? 0 : 1);
  }
})();

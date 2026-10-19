require('dotenv').config();
const jwt = require('jsonwebtoken');
const db = require('./db');
const B = 'http://127.0.0.1:3000';

async function req(method, url, body, headers) {
  const r = await fetch(url, {
    method,
    headers: Object.assign({ 'Content-Type': 'application/json' }, headers || {}),
    body: body ? JSON.stringify(body) : undefined,
  });
  let d; try { d = await r.json(); } catch { d = null; }
  return { status: r.status, data: d };
}

let pass = 0, fail = 0;
function check(label, cond, detail) {
  if (cond) { pass++; console.log(`  ✅ ${label} ${detail || ''}`); }
  else { fail++; console.log(`  ❌ ${label} ${detail || ''}`); }
}

(async () => {
  console.log('########## VERIFIKASI PERBAIKAN ##########\n');

  // siapkan token
  const guruRow = (await db.query("SELECT id,email FROM users WHERE email='guru@sekolah.id'")).rows[0];
  const adminRow = (await db.query("SELECT id,email FROM users WHERE email='admin@sekolah.com'")).rows[0];
  const tokGuru = jwt.sign({ id: guruRow.id, email: guruRow.email }, process.env.JWT_SECRET, { expiresIn: '1h' });
  const tokAdmin = jwt.sign({ id: adminRow.id, email: adminRow.email }, process.env.JWT_SECRET, { expiresIn: '1h' });
  const sA = (await db.query('SELECT id,nis,name,password_hash FROM students ORDER BY nis LIMIT 1')).rows[0];
  const tokSiswa = jwt.sign({ id: sA.id, nis: sA.nis, role: 'User' }, process.env.JWT_SECRET, { expiresIn: '1h' });
  const HG = { Authorization: 'Bearer ' + tokGuru };
  const HA = { Authorization: 'Bearer ' + tokAdmin };
  const HS = { Authorization: 'Bearer ' + tokSiswa };

  // K-1
  console.log('K-1. Password siswa tidak lagi = NIS');
  const k1 = await req('POST', B + '/auth/student-login', { nis: sA.nis, password: sA.nis });
  check('login password=NIS DITOLAK', k1.status === 401 || k1.status === 403, `(status ${k1.status}: ${JSON.stringify(k1.data)})`);
  const k1b = await req('POST', B + '/auth/student-login', { nis: sA.nis, password: 'salahbanget' });
  check('password salah ditolak', k1b.status === 401, `(${k1b.status})`);

  // K-2
  console.log('\nK-2. Bulk delete dibatasi + wajib konfirmasi');
  const k2a = await req('DELETE', B + '/api/assessments/bulk', { where: { semester: 1 } }, HG);
  check('tanpa confirm DITOLAK', k2a.status === 400, `(${k2a.status}: ${JSON.stringify(k2a.data)})`);

  // K-3
  console.log('\nK-3. Guru tidak bisa hapus siswa');
  const k3 = await req('DELETE', B + '/api/students/' + sA.id, null, HG);
  check('Guru DELETE students = 403', k3.status === 403, `(${k3.status})`);
  const k3b = await req('DELETE', B + '/api/students/' + sA.id, null, HA);
  check('Admin masih boleh (bukan 403)', k3b.status !== 403, `(${k3b.status})`);

  // K-4
  console.log('\nK-4. Guru tidak bisa baca profiles');
  const k4 = await req('GET', B + '/api/profiles', null, HG);
  check('Guru GET profiles = 403', k4.status === 403, `(${k4.status})`);
  const k4b = await req('GET', B + '/api/profiles', null, HA);
  check('Admin GET profiles = 200', k4b.status === 200, `(${k4b.status})`);
  const k4c = await req('POST', B + '/api/rpc/list_staff_accounts', {}, HA);
  check('RPC list_staff_accounts (admin) = 200', k4c.status === 200, `(${k4c.status})`);

  // K-5
  console.log('\nK-5. Siswa tidak lihat NIK/NPWP guru');
  const k5 = await req('GET', B + '/api/teachers', null, HS);
  const f = (k5.data && k5.data[0]) || {};
  const bocor = ['nik', 'nip', 'npwp', 'phone', 'address', 'birth_date'].filter(x => x in f);
  check('kolom sensitif TIDAK ada', k5.status === 200 && bocor.length === 0, `(status ${k5.status}, bocor: ${JSON.stringify(bocor)}, kolom: ${Object.keys(f).join(',')})`);
  const k5b = await req('GET', B + '/api/teachers', null, HG);
  check('Guru tetap lihat lengkap', k5b.status === 200 && 'nik' in (k5b.data[0] || {}), `(${k5b.status})`);

  // T-2
  console.log('\nT-2. SSE tolak akun belum verifikasi');
  const rnd = 'audit' + Date.now() + '@t.com';
  const reg = await req('POST', B + '/auth/register', { email: rnd, password: 'Password123', full_name: 'X' });
  if (reg.data && reg.data.token) {
    const t2 = await fetch(B + '/api/events?token=' + reg.data.token);
    check('akun belum verifikasi ditolak', t2.status === 403, `(${t2.status})`);
    await db.query('DELETE FROM users WHERE email=$1', [rnd]);
  }

  // T-3
  console.log('\nT-3. Upload tidak publik');
  const t3 = await fetch(B + '/uploads/1790177993180-531756559.jpg');
  check('tanpa token = 403', t3.status === 403, `(${t3.status})`);
  const t3b = await fetch(B + '/uploads/1790177993180-531756559.jpg', { headers: HG });
  check('dengan token = 200', t3b.status === 200, `(${t3b.status})`);

  // T-6
  console.log('\nT-6. Pesan error NIS seragam');
  const t6a = await req('POST', B + '/auth/student-login', { nis: '999999', password: 'x' });
  const t6b = await req('POST', B + '/auth/student-login', { nis: sA.nis, password: 'x' });
  check('pesan sama', JSON.stringify(t6a.data) === JSON.stringify(t6b.data), `(${JSON.stringify(t6a.data)} vs ${JSON.stringify(t6b.data)})`);

  // S-6
  console.log('\nS-6. UNIQUE assessment');
  try {
    await db.query("INSERT INTO assessments (student_id, category, semester, score) VALUES ($1,'UJI',1,'BSB')", [sA.id]);
    await db.query("INSERT INTO assessments (student_id, category, semester, score) VALUES ($1,'UJI',1,'BSB')", [sA.id]);
    check('duplikat ditolak', false, '(duplikat MASIH bisa masuk)');
  } catch (e) {
    check('duplikat ditolak DB', e.code === '23505', `(${e.code})`);
  } finally {
    await db.query("DELETE FROM assessments WHERE category='UJI'");
  }

  // set_student_password RPC
  console.log('\nRPC set_student_password (pengganti login NIS)');
  const sp = await req('POST', B + '/api/rpc/set_student_password', { p_nis: sA.nis, p_auto: true }, HG);
  check('guru bisa set password siswa', sp.status === 200 && sp.data.password, `(${sp.status})`);
  if (sp.data && sp.data.password) {
    const lg = await req('POST', B + '/auth/student-login', { nis: sA.nis, password: sp.data.password });
    check('siswa bisa login dgn password baru', lg.status === 200, `(${lg.status})`);
  }

  console.log(`\n########## HASIL: ${pass} LULUS, ${fail} GAGAL ##########`);
  process.exit(fail === 0 ? 0 : 1);
})().catch(e => { console.error('FATAL', e.message); process.exit(1); });

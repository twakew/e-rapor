require('dotenv').config();
const db = require('./db');
const bcrypt = require('bcrypt');

(async () => {
  console.log('=== S-6: tambah UNIQUE (student_id, category, semester) ===');
  try {
    // bersihkan duplikat dulu (kalau ada) sebelum bikin unique index
    const dup = await db.query(`
      DELETE FROM assessments a USING assessments b
       WHERE a.ctid < b.ctid
         AND a.student_id = b.student_id
         AND a.category = b.category
         AND a.semester = b.semester`);
    console.log('duplikat dihapus:', dup.rowCount);
    await db.query(`CREATE UNIQUE INDEX IF NOT EXISTS assessments_student_cat_sem_uidx
                    ON assessments (student_id, category, semester)`);
    console.log('unique index: OK');
  } catch (e) { console.log('GAGAL:', e.message); }

  console.log('\n=== K-1: set password untuk 30 siswa (generate acak) ===');
  const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  const crypto = require('crypto');
  const s = await db.query('SELECT nis, name, password_hash FROM students ORDER BY nis');
  let done = 0;
  const list = [];
  for (const row of s.rows) {
    if (row.password_hash) continue; // sudah punya, jangan timpa
    const pwd = Array.from(crypto.randomBytes(8)).map(b => chars[b % chars.length]).join('');
    const hash = await bcrypt.hash(pwd, 10);
    await db.query('UPDATE students SET password_hash=$1 WHERE nis=$2', [hash, row.nis]);
    list.push(`${row.nis} | ${row.name} | ${pwd}`);
    done++;
  }
  console.log('siswa diberi password:', done);
  require('fs').writeFileSync('C:/Users/Andre/AppData/Local/Temp/_siswa_pwd.txt', list.join('\n'), 'utf8');
  console.log('daftar password ditulis ke _siswa_pwd.txt');

  const cek = await db.query('SELECT count(*) FROM students WHERE password_hash IS NULL');
  console.log('siswa TANPA password sekarang:', cek.rows[0].count);
  process.exit(0);
})().catch(e => { console.error('FATAL', e.message); process.exit(1); });

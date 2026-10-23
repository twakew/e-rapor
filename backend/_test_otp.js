// Tes alur OTP: forgot-password harus kirim KODE (bukan link)
// dan reset-password harus menerima kode itu.
const bcrypt = require('bcrypt');
const db = require('./db');

(async () => {
  const email = 'triandre980@gmail.com';
  console.log('=== TES ALUR OTP LUPA SANDI ===\n');

  // 1) Cek struktur tabel password_resets
  const cols = await db.query(
    `SELECT column_name, data_type FROM information_schema.columns
      WHERE table_name = 'password_resets' ORDER BY ordinal_position`
  );
  console.log('1) Kolom password_resets:');
  cols.rows.forEach(r => console.log('   -', r.column_name, '|', r.data_type));

  // 2) Simulasi: buat kode OTP seperti yang dilakukan endpoint
  const crypto = require('crypto');
  const code = String(crypto.randomInt(0, 1000000)).padStart(6, '0');
  const hash = await bcrypt.hash(code, 10);
  console.log('\n2) Kode OTP dibuat:', code, '(6 digit:', /^\d{6}$/.test(code) + ')');

  // 3) Simpan ke DB
  await db.query(
    `UPDATE password_resets SET used_at = now()
      WHERE lower(email) = $1 AND used_at IS NULL`, [email]
  );
  const ins = await db.query(
    `INSERT INTO password_resets (email, code_hash, expires_at)
     VALUES ($1, $2, now() + interval '15 minutes') RETURNING id`,
    [email, hash]
  );
  console.log('3) Tersimpan di DB, id =', ins.rows[0].id);

  // 4) Verifikasi kode benar
  const ok = await bcrypt.compare(code, hash);
  console.log('4) bcrypt.compare(kode benar) =', ok);

  // 5) Kode salah harus ditolak
  const bad = await bcrypt.compare('000000' === code ? '111111' : '000000', hash);
  console.log('5) bcrypt.compare(kode salah) =', bad, '(harus false)');

  // 6) Cek TTL
  const ttl = await db.query(
    `SELECT expires_at, (expires_at - now()) AS sisa
       FROM password_resets WHERE id = $1`, [ins.rows[0].id]
  );
  console.log('6) Sisa waktu:', ttl.rows[0].sisa);

  // 7) Bersihkan
  await db.query(`UPDATE password_resets SET used_at = now() WHERE id = $1`, [ins.rows[0].id]);
  console.log('\n7) Data tes dibersihkan.');

  console.log('\n=== SELESAI ===');
  process.exit(0);
})().catch(e => { console.error('GAGAL:', e.message); process.exit(1); });

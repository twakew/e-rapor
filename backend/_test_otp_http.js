// Tes endpoint HTTP: pastikan forgot-password mengirim KODE, bukan tautan.
const http = require('http');

function post(path, body) {
  return new Promise((resolve, reject) => {
    const data = JSON.stringify(body);
    const req = http.request({
      hostname: '127.0.0.1', port: 3000, path, method: 'POST',
      headers: { 'Content-Type': 'application/json', 'Content-Length': Buffer.byteLength(data) },
    }, res => {
      let s = ''; res.on('data', d => s += d);
      res.on('end', () => resolve({ status: res.statusCode, body: s }));
    });
    req.on('error', reject);
    req.write(data); req.end();
  });
}

(async () => {
  console.log('=== TES ENDPOINT HTTP ===\n');

  // 1) Email tidak terdaftar -> jawaban seragam (anti-enumerasi)
  let r = await post('/auth/forgot-password', { email: 'tidak-ada-xyz@contoh.com' });
  console.log('1) Email tak terdaftar ->', r.status, r.body.slice(0, 110));

  // 2) Email kosong -> 400
  r = await post('/auth/forgot-password', { email: '' });
  console.log('2) Email kosong       ->', r.status, r.body.slice(0, 80));

  // 3) Email terdaftar -> cek apakah SMTP aktif
  r = await post('/auth/forgot-password', { email: 'triandre980@gmail.com' });
  console.log('3) Email terdaftar    ->', r.status, r.body.slice(0, 160));

  // 4) Reset dengan kode ngawur -> harus ditolak
  r = await post('/auth/reset-password', {
    email: 'triandre980@gmail.com', code: '999999', password: 'TesSandi123',
  });
  console.log('4) Kode ngawur        ->', r.status, r.body.slice(0, 120));

  // 5) Password terlalu pendek -> 400
  r = await post('/auth/reset-password', {
    email: 'triandre980@gmail.com', code: '123456', password: 'abc',
  });
  console.log('5) Sandi < 8 karakter ->', r.status, r.body.slice(0, 90));

  // 6) Link reset lama masih ada? (endpoint GET, boleh tetap ada sebagai cadangan)
  console.log('\n=== SELESAI ===');
})().catch(e => { console.error('GAGAL:', e.message); process.exit(1); });

const express = require('express');
const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const mailer = require('../mailer');
let db = null;
try { db = require('../db'); } catch (_) {}

const router = express.Router();

// ---------------------------------------------------------------------------
// Kunci akses halaman setup.
//   - Pakai SETUP_KEY dari .env bila ada.
//   - Kalau tidak ada, buat otomatis & simpan di file (chmod 600) supaya
//     admin bisa membacanya lewat SSH. Halaman TIDAK bisa dibuka tanpa kunci.
// ---------------------------------------------------------------------------
const KEY_FILE = path.join(__dirname, '..', '.setup_key');

function setupKey() {
  if (process.env.SETUP_KEY && process.env.SETUP_KEY.trim()) return process.env.SETUP_KEY.trim();
  try {
    if (fs.existsSync(KEY_FILE)) {
      const k = fs.readFileSync(KEY_FILE, 'utf8').trim();
      if (k) return k;
    }
  } catch (_) {}
  const k = crypto.randomBytes(16).toString('hex');
  try {
    fs.writeFileSync(KEY_FILE, k, { mode: 0o600 });
  } catch (e) {
    console.error('[setup-email] gagal tulis kunci:', e.message);
  }
  return k;
}

function checkKey(req) {
  const k = String(req.query.key || (req.body && req.body.key) || '').trim();
  const real = setupKey();
  if (!k || k.length !== real.length) return false;
  try { return crypto.timingSafeEqual(Buffer.from(k), Buffer.from(real)); } catch (_) { return false; }
}

function page(body, msg, ok) {
  const banner = msg
    ? `<div style="padding:14px 16px;border-radius:10px;margin:0 0 20px;font-size:13px;
        background:${ok ? '#ecfdf5' : '#fef2f2'};color:${ok ? '#047857' : '#b91c1c'};
        border:1px solid ${ok ? '#a7f3d0' : '#fecaca'}">${msg}</div>`
    : '';
  return `<!doctype html><html lang="id"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Setup Email - e-Rapor</title>
<style>
  *{box-sizing:border-box}
  body{margin:0;padding:24px;background:#f1f5f9;font-family:'Segoe UI',system-ui,sans-serif;color:#0f172a}
  .card{max-width:520px;margin:0 auto;background:#fff;border:1px solid #e2e8f0;border-radius:16px;padding:28px;
        box-shadow:0 8px 30px rgba(15,23,42,.06)}
  h1{margin:0 0 6px;font-size:19px}
  p.sub{margin:0 0 22px;color:#64748b;font-size:13px;line-height:1.55}
  label{display:block;font-size:12px;font-weight:600;color:#334155;margin:0 0 6px}
  input{width:100%;padding:11px 13px;border:1px solid #cbd5e1;border-radius:10px;font-size:14px;
        font-family:inherit;margin:0 0 14px;background:#fff}
  input:focus{outline:none;border-color:#3b82f6;box-shadow:0 0 0 3px rgba(59,130,246,.12)}
  button{width:100%;padding:13px;border:none;border-radius:10px;background:#2563eb;color:#fff;
         font-size:14px;font-weight:700;cursor:pointer;font-family:inherit}
  button:hover{background:#1d4ed8}
  button.ghost{background:#f1f5f9;color:#334155;margin-top:10px}
  button.ghost:hover{background:#e2e8f0}
  .hint{font-size:11.5px;color:#94a3b8;line-height:1.6;margin:14px 0 0}
  code{background:#f1f5f9;padding:2px 6px;border-radius:5px;font-size:11.5px}
  .row{display:flex;gap:12px}.row>div{flex:1}
</style></head><body>
<div class="card">
  <h1>Setup Email e-Rapor</h1>
  <p class="sub">Aktifkan pengiriman email agar fitur <b>reset kata sandi</b> berfungsi.
  Gunakan <b>App Password</b> Gmail (16 karakter), bukan password Gmail biasa.</p>
  ${banner}
  ${body}
</div></body></html>`;
}

// ---- Halaman form -----------------------------------------------------------
router.get('/setup-email', async (req, res) => {
  if (!checkKey(req)) {
    return res.status(403).send(page(
      `<p class="sub">Akses ditolak. Buka halaman ini dengan kunci yang benar:</p>
       <p class="hint"><code>/setup-email?key=KUNCI</code></p>
       <p class="hint">Kunci ada di file <code>.setup_key</code> di folder backend
       (baca lewat SSH: <code>cat /home/andre/lapor-backend/.setup_key</code>).</p>`, null, false));
  }

  let cfg = { host: 'smtp.gmail.com', port: 587, secure: false, user: '', from: '' };
  let aktif = false;
  try {
    const c = await mailer.getConfig(true);
    cfg = { host: c.host || cfg.host, port: c.port || 587, secure: !!c.secure, user: c.user || '', from: c.from || '' };
    aktif = !!(c.host && c.user && c.pass);
  } catch (_) {}

  const status = aktif
    ? `<div style="padding:12px 14px;border-radius:10px;background:#ecfdf5;border:1px solid #a7f3d0;
        color:#047857;font-size:12.5px;margin:0 0 18px">
        <b>Email sudah aktif.</b> Pengirim: ${cfg.user}
       </div>`
    : `<div style="padding:12px 14px;border-radius:10px;background:#fffbeb;border:1px solid #fde68a;
        color:#92400e;font-size:12.5px;margin:0 0 18px">
        <b>Email belum aktif.</b> Isi form di bawah untuk mengaktifkan.
       </div>`;

  const PRESETS = [
    { id: 'gmail', label: 'Gmail (App Password)', host: 'smtp.gmail.com', port: 587,
      userHint: 'nama@gmail.com', passHint: '16 huruf App Password',
      note: 'Wajib aktifkan Verifikasi 2 Langkah dulu, lalu buat App Password di myaccount.google.com/apppasswords.' },
    { id: 'brevo', label: 'Brevo (gratis 300/hari, tanpa 2 langkah)', host: 'smtp-relay.brevo.com', port: 587,
      userHint: 'email login Brevo', passHint: 'SMTP Key dari dashboard Brevo',
      note: 'Daftar gratis di brevo.com → SMTP & API → SMTP Key. Tidak perlu verifikasi 2 langkah.' },
    { id: 'resend', label: 'Resend (gratis 100/hari)', host: 'smtp.resend.com', port: 587,
      userHint: 'resend', passHint: 'API Key (re_...)',
      note: 'Daftar di resend.com → API Keys. Username selalu "resend", password = API Key.' },
    { id: 'sendgrid', label: 'SendGrid (gratis 100/hari)', host: 'smtp.sendgrid.net', port: 587,
      userHint: 'apikey', passHint: 'API Key (SG....)',
      note: 'Daftar di sendgrid.com → Settings → API Keys. Username selalu "apikey".' },
    { id: 'mailersend', label: 'MailerSend (gratis 3000/bulan)', host: 'smtp.mailersend.net', port: 587,
      userHint: 'email login MailerSend', passHint: 'SMTP password dari dashboard',
      note: 'Daftar di mailersend.com → Domains → SMTP.' },
    { id: 'custom', label: 'Lainnya / email sekolah (cPanel)', host: '', port: 587,
      userHint: 'email@domainsekolah.sch.id', passHint: 'password email',
      note: 'Email sekolah biasanya: mail.domainsekolah.sch.id port 465 (SSL) atau 587.' },
  ];
  const curPreset = PRESETS.find((p) => p.host && p.host === cfg.host) || PRESETS[0];

  const opts = PRESETS.map((p) =>
    `<option value="${p.id}" ${p.id === curPreset.id ? 'selected' : ''}>${p.label}</option>`
  ).join('');

  res.send(page(`
    ${status}
    <form method="POST" action="/setup-email/save?key=${encodeURIComponent(String(req.query.key))}">

      <label>Penyedia Email</label>
      <select name="preset" id="preset" onchange="applyPreset(this.value)"
              style="width:100%;padding:11px 13px;border:1px solid #cbd5e1;border-radius:10px;
                     font-size:14px;font-family:inherit;margin:0 0 6px;background:#fff">
        ${opts}
      </select>
      <p class="hint" id="presetNote" style="margin:0 0 16px">${curPreset.note}</p>

      <label>Email / Username SMTP</label>
      <input name="user" type="text" required id="userInput"
             placeholder="${curPreset.userHint}" value="${cfg.user}">

      <label id="passLabel">Password / API Key / App Password</label>
      <input name="pass" type="password" id="passInput" placeholder="${curPreset.passHint}"
             autocomplete="off" ${aktif ? '' : 'required'}>
      ${aktif ? '<p class="hint" style="margin:-8px 0 14px">Kosongkan bila tidak ingin mengganti password.</p>' : ''}

      <div class="row">
        <div>
          <label>SMTP Host</label>
          <input name="host" id="hostInput" value="${cfg.host}">
        </div>
        <div style="max-width:110px">
          <label>Port</label>
          <input name="port" id="portInput" value="${cfg.port}">
        </div>
      </div>

      <label>Nama Pengirim (opsional)</label>
      <input name="from" placeholder="e-Rapor TK IT Al-Hanif" value="${cfg.from}">

      <button type="submit">Simpan &amp; Uji Koneksi</button>
    </form>
    <form method="POST" action="/setup-email/test?key=${encodeURIComponent(String(req.query.key))}">
      <button class="ghost" type="submit">Kirim Email Percobaan</button>
    </form>
    <p class="hint">Belum punya App Password Gmail? Pakai <b>Brevo</b> (gratis 300 email/hari,
      tidak perlu Verifikasi 2 Langkah) — pilih di daftar "Penyedia Email".</p>
    <script>
      const PRESETS = ${JSON.stringify(PRESETS)};
      function applyPreset(id) {
        const p = PRESETS.find(x => x.id === id);
        if (!p) return;
        if (p.host) {
          document.getElementById('hostInput').value = p.host;
          document.getElementById('portInput').value = p.port;
        }
        document.getElementById('userInput').placeholder = p.userHint;
        document.getElementById('passInput').placeholder = p.passHint;
        document.getElementById('presetNote').textContent = p.note;
        if (id === 'resend') document.getElementById('userInput').value = 'resend';
        else if (id === 'sendgrid') document.getElementById('userInput').value = 'apikey';
      }
    </script>
  `, req.query.msg || null, req.query.ok === '1'));
});

// ---- Simpan konfigurasi -----------------------------------------------------
router.post('/setup-email/save', express.urlencoded({ extended: true }), async (req, res) => {
  if (!checkKey(req)) return res.status(403).send('Akses ditolak');

  const user = String(req.body.user || '').trim();
  const pass = String(req.body.pass || '').replace(/\s+/g, '');
  const host = String(req.body.host || 'smtp.gmail.com').trim();
  const port = parseInt(req.body.port || '587', 10);
  const fromName = String(req.body.from || '').trim();

  // Username bisa berupa email (Gmail/Brevo/sekolah) ATAU token tetap
  // seperti "resend" / "apikey" (Resend & SendGrid). Jangan paksa '@'.
  if (!user) {
    return res.redirect(`/setup-email?key=${encodeURIComponent(req.query.key)}&ok=0&msg=${encodeURIComponent('Email / username SMTP wajib diisi.')}`);
  }
  const looksEmail = user.includes('@');
  const isTokenUser = ['resend', 'apikey'].includes(user.toLowerCase());
  if (!looksEmail && !isTokenUser) {
    return res.redirect(`/setup-email?key=${encodeURIComponent(req.query.key)}&ok=0&msg=${encodeURIComponent('Username SMTP tidak valid. Isi email, atau "resend"/"apikey" untuk layanan tersebut.')}`);
  }

  // Kalau password dikosongkan, pakai yang lama.
  let finalPass = pass;
  if (!finalPass) {
    const cur = await mailer.getConfig(true);
    finalPass = cur.pass || '';
  }
  if (!finalPass) {
    return res.redirect(`/setup-email?key=${encodeURIComponent(req.query.key)}&ok=0&msg=${encodeURIComponent('App Password wajib diisi.')}`);
  }

  const cfg = {
    host,
    port,
    secure: port === 465,
    user,
    pass: finalPass,
    from: fromName ? `${fromName} <${user}>` : user,
  };

  const v = await mailer.verifyConfig(cfg);
  if (!v.ok) {
    return res.redirect(`/setup-email?key=${encodeURIComponent(req.query.key)}&ok=0&msg=${encodeURIComponent('Koneksi SMTP gagal: ' + v.error + ' — periksa App Password (bukan password Gmail biasa).')}`);
  }

  try {
    await mailer.saveConfig(cfg);
    // simpan juga ke .env agar bertahan bila tabel di-reset
    try {
      const envf = path.join(__dirname, '..', '.env');
      let s = fs.existsSync(envf) ? fs.readFileSync(envf, 'utf8') : '';
      s = s.split('\n').filter((l) => !/^(SMTP_HOST|SMTP_PORT|SMTP_SECURE|SMTP_USER|SMTP_PASS|MAIL_FROM)=/.test(l)).join('\n');
      s += `\nSMTP_HOST=${host}\nSMTP_PORT=${port}\nSMTP_SECURE=${cfg.secure}\nSMTP_USER=${user}\nSMTP_PASS=${finalPass}\nMAIL_FROM="${cfg.from}"\n`;
      fs.writeFileSync(envf, s, { mode: 0o600 });
    } catch (e) {
      console.error('[setup-email] gagal tulis .env:', e.message);
    }
    res.redirect(`/setup-email?key=${encodeURIComponent(req.query.key)}&ok=1&msg=${encodeURIComponent('Berhasil! Login SMTP terverifikasi dan email aktif.')}`);
  } catch (e) {
    res.redirect(`/setup-email?key=${encodeURIComponent(req.query.key)}&ok=0&msg=${encodeURIComponent('Gagal menyimpan: ' + e.message)}`);
  }
});

// ---- Kirim email percobaan --------------------------------------------------
router.post('/setup-email/test', express.urlencoded({ extended: true }), async (req, res) => {
  if (!checkKey(req)) return res.status(403).send('Akses ditolak');
  const cfg = await mailer.getConfig(true);
  const target = cfg.user;
  if (!target) {
    return res.redirect(`/setup-email?key=${encodeURIComponent(req.query.key)}&ok=0&msg=${encodeURIComponent('Email pengirim belum diatur.')}`);
  }
  const out = await mailer.sendTest(target);
  const msg = out.sent ? `Email percobaan terkirim ke ${target}. Cek inbox (dan folder spam).` : `Gagal kirim: ${out.reason}`;
  res.redirect(`/setup-email?key=${encodeURIComponent(req.query.key)}&ok=${out.sent ? 1 : 0}&msg=${encodeURIComponent(msg)}`);
});

module.exports = router;

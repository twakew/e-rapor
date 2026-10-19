const nodemailer = require('nodemailer');

// ============================================================================
// Modul email untuk reset kata sandi.
//
// Sumber konfigurasi (berurutan):
//   1. Tabel `app_settings` di database  -> bisa diisi lewat halaman /setup-email
//   2. Variabel lingkungan (.env)        -> SMTP_HOST, SMTP_USER, SMTP_PASS, ...
//
// Konfigurasi dari DB dipakai lebih dulu supaya admin bisa mengaktifkan email
// TANPA restart server (cache 15 detik).
// ============================================================================

let db = null;
try { db = require('./db'); } catch (e) { console.error('[mailer] db tidak tersedia:', e.message); }

const TTL_MS = 15 * 1000;
let _cache = { at: 0, cfg: null };

function envConfig() {
  const host = (process.env.SMTP_HOST || '').trim();
  const user = (process.env.SMTP_USER || '').trim();
  const pass = (process.env.SMTP_PASS || '').trim();
  const port = parseInt(process.env.SMTP_PORT || '587', 10);
  const secure = String(process.env.SMTP_SECURE || 'false').toLowerCase() === 'true';
  const from = (process.env.MAIL_FROM || user || '').trim();
  return { host, port, secure, user, pass, from, source: 'env' };
}

async function dbConfig() {
  if (!db) return null;
  try {
    const r = await db.query(
      `SELECT key, value FROM app_settings
        WHERE key IN ('smtp_host','smtp_port','smtp_secure','smtp_user','smtp_pass','mail_from')`
    );
    const m = {};
    for (const row of r.rows) m[row.key] = row.value;
    if (!m.smtp_host || !m.smtp_user || !m.smtp_pass) return null;
    return {
      host: m.smtp_host,
      port: parseInt(m.smtp_port || '587', 10),
      secure: String(m.smtp_secure || 'false').toLowerCase() === 'true',
      user: m.smtp_user,
      pass: m.smtp_pass,
      from: m.mail_from || m.smtp_user,
      source: 'db',
    };
  } catch (e) {
    return null;
  }
}

async function getConfig(force) {
  if (!force && _cache.cfg && Date.now() - _cache.at < TTL_MS) return _cache.cfg;
  const c = (await dbConfig()) || envConfig();
  _cache = { at: Date.now(), cfg: c };
  return c;
}

async function isEnabled() {
  const c = await getConfig();
  return !!(c.host && c.user && c.pass);
}

// Simpan konfigurasi ke DB (tanpa restart server).
async function saveConfig(cfg) {
  const pairs = [
    ['smtp_host', cfg.host],
    ['smtp_port', String(cfg.port)],
    ['smtp_secure', String(!!cfg.secure)],
    ['smtp_user', cfg.user],
    ['smtp_pass', cfg.pass],
    ['mail_from', cfg.from || cfg.user],
  ];
  for (const [k, v] of pairs) {
    await db.query(
      `INSERT INTO app_settings (key, value, updated_at) VALUES ($1,$2, now())
       ON CONFLICT (key) DO UPDATE SET value = EXCLUDED.value, updated_at = now()`,
      [k, v]
    );
  }
  _cache = { at: 0, cfg: null };
}

function buildTransport(cfg) {
  return nodemailer.createTransport({
    host: cfg.host,
    port: cfg.port,
    secure: cfg.secure,
    auth: { user: cfg.user, pass: cfg.pass },
    tls: { rejectUnauthorized: false },
    connectionTimeout: 15000,
    greetingTimeout: 15000,
    socketTimeout: 20000,
  });
}

// Uji login SMTP tanpa mengirim apa pun.
async function verifyConfig(cfg) {
  try {
    await buildTransport(cfg).verify();
    return { ok: true };
  } catch (e) {
    return { ok: false, error: (e && e.message) || 'gagal konek' };
  }
}

/**
 * Kirim email reset kata sandi.
 * @param {string} to    alamat tujuan
 * @param {string} name  nama penerima
 * @param {string} code  kode reset 6 digit
 * @param {number} minutes berlaku berapa menit
 * @returns {Promise<{sent:boolean, reason?:string}>}
 */
async function sendResetCode(to, name, code, minutes) {
  const cfg = await getConfig();
  if (!cfg.host || !cfg.user || !cfg.pass) {
    return { sent: false, reason: 'SMTP belum dikonfigurasi' };
  }
  const safeName = String(name || 'Pengguna').replace(/[<>]/g, '');
  const html = `
  <div style="font-family:Segoe UI,Arial,sans-serif;max-width:520px;margin:0 auto;padding:24px;background:#f8fafc">
    <div style="background:#ffffff;border-radius:16px;padding:32px;border:1px solid #e2e8f0">
      <h2 style="margin:0 0 8px;color:#0f172a;font-size:20px">Reset Kata Sandi</h2>
      <p style="color:#475569;font-size:14px;line-height:1.6;margin:0 0 20px">
        Halo <b>${safeName}</b>,<br>
        Kami menerima permintaan untuk mengatur ulang kata sandi akun e-Rapor Anda.
        Masukkan kode di bawah pada aplikasi:
      </p>
      <div style="background:#eff6ff;border:2px dashed #3b82f6;border-radius:12px;padding:20px;text-align:center;margin:0 0 20px">
        <div style="font-size:34px;font-weight:800;letter-spacing:10px;color:#1d4ed8;font-family:monospace">${code}</div>
      </div>
      <p style="color:#64748b;font-size:13px;line-height:1.6;margin:0 0 8px">
        Kode ini berlaku <b>${minutes} menit</b> dan hanya bisa dipakai satu kali.
      </p>
      <p style="color:#64748b;font-size:13px;line-height:1.6;margin:0">
        Jika Anda tidak meminta reset kata sandi, abaikan email ini &mdash;
        kata sandi Anda tidak akan berubah.
      </p>
      <hr style="border:none;border-top:1px solid #e2e8f0;margin:24px 0">
      <p style="color:#94a3b8;font-size:11px;margin:0">
        e-Rapor TK IT Al-Hanif Ledeng &middot; email otomatis, jangan dibalas.
      </p>
    </div>
  </div>`;

  try {
    await buildTransport(cfg).sendMail({
      from: cfg.from || cfg.user,
      to,
      subject: 'Kode Reset Kata Sandi - e-Rapor',
      text:
        `Halo ${safeName},\n\nKode reset kata sandi Anda: ${code}\n\n` +
        `Kode berlaku ${minutes} menit dan hanya bisa dipakai sekali.\n` +
        `Jika Anda tidak meminta ini, abaikan email ini.\n\ne-Rapor TK IT Al-Hanif Ledeng`,
      html,
    });
    return { sent: true };
  } catch (e) {
    console.error('[mailer] gagal kirim:', e && e.message);
    return { sent: false, reason: (e && e.message) || 'gagal kirim email' };
  }
}

// Kirim email berisi LINK reset kata sandi (bukan kode).
async function sendResetLink(to, name, link, minutes) {
  const cfg = await getConfig();
  if (!cfg.host || !cfg.user || !cfg.pass) {
    return { sent: false, reason: 'SMTP belum dikonfigurasi' };
  }
  const safeName = String(name || 'Pengguna').replace(/[<>]/g, '');
  const html = `
  <div style="font-family:Segoe UI,Arial,sans-serif;max-width:520px;margin:0 auto;padding:24px;background:#f8fafc">
    <div style="background:#ffffff;border-radius:16px;padding:32px;border:1px solid #e2e8f0">
      <h2 style="margin:0 0 8px;color:#0f172a;font-size:20px">Reset Kata Sandi</h2>
      <p style="color:#475569;font-size:14px;line-height:1.6;margin:0 0 22px">
        Halo <b>${safeName}</b>,<br>
        Kami menerima permintaan untuk mengatur ulang kata sandi akun e-Rapor Anda.
        Klik tombol di bawah untuk membuat kata sandi baru:
      </p>
      <div style="text-align:center;margin:0 0 22px">
        <a href="${link}" style="display:inline-block;background:#2563eb;color:#ffffff;
           text-decoration:none;padding:14px 32px;border-radius:10px;font-weight:700;font-size:15px">
           Atur Kata Sandi Baru
        </a>
      </div>
      <p style="color:#64748b;font-size:13px;line-height:1.6;margin:0 0 8px">
        Tombol tidak berfungsi? Salin tautan ini ke browser:
      </p>
      <p style="word-break:break-all;background:#f1f5f9;padding:10px;border-radius:8px;
         font-size:11.5px;color:#334155;margin:0 0 18px">${link}</p>
      <p style="color:#64748b;font-size:13px;line-height:1.6;margin:0 0 8px">
        Tautan berlaku <b>${minutes} menit</b> dan hanya bisa dipakai satu kali.
      </p>
      <p style="color:#64748b;font-size:13px;line-height:1.6;margin:0">
        Jika Anda tidak meminta reset kata sandi, abaikan email ini &mdash;
        kata sandi Anda tidak akan berubah.
      </p>
      <hr style="border:none;border-top:1px solid #e2e8f0;margin:24px 0">
      <p style="color:#94a3b8;font-size:11px;margin:0">
        e-Rapor TK IT Al-Hanif Ledeng &middot; email otomatis, jangan dibalas.
      </p>
    </div>
  </div>`;

  try {
    await buildTransport(cfg).sendMail({
      from: cfg.from || cfg.user,
      to,
      subject: 'Reset Kata Sandi - e-Rapor',
      text:
        `Halo ${safeName},\n\nBuka tautan berikut untuk membuat kata sandi baru:\n\n${link}\n\n` +
        `Tautan berlaku ${minutes} menit dan hanya bisa dipakai sekali.\n` +
        `Jika Anda tidak meminta ini, abaikan email ini.\n\ne-Rapor TK IT Al-Hanif Ledeng`,
      html,
    });
    return { sent: true };
  } catch (e) {
    console.error('[mailer] gagal kirim link:', e && e.message);
    return { sent: false, reason: (e && e.message) || 'gagal kirim email' };
  }
}

// Kirim email percobaan (dipakai halaman setup).
async function sendTest(to) {
  const cfg = await getConfig(true);
  if (!cfg.host || !cfg.user || !cfg.pass) return { sent: false, reason: 'SMTP belum dikonfigurasi' };
  try {
    await buildTransport(cfg).sendMail({
      from: cfg.from || cfg.user,
      to,
      subject: 'Tes Email e-Rapor',
      text: 'Berhasil! Server e-Rapor sudah bisa mengirim email. Fitur reset kata sandi aktif.',
      html: `<div style="font-family:Segoe UI,Arial,sans-serif;padding:24px">
        <h2 style="color:#0f172a">Berhasil</h2>
        <p style="color:#475569">Server e-Rapor sudah bisa mengirim email.
        Fitur <b>reset kata sandi lewat email</b> kini aktif.</p></div>`,
    });
    return { sent: true };
  } catch (e) {
    return { sent: false, reason: (e && e.message) || 'gagal kirim' };
  }
}

module.exports = { isEnabled, getConfig, saveConfig, verifyConfig, sendResetCode, sendResetLink, sendTest };

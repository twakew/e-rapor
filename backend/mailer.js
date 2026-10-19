const nodemailer = require('nodemailer');

// Pengirim email untuk reset kata sandi.
//
// Konfigurasi lewat .env (JANGAN hardcode kredensial):
//   SMTP_HOST=smtp.gmail.com
//   SMTP_PORT=587
//   SMTP_SECURE=false
//   SMTP_USER=alamat@gmail.com
//   SMTP_PASS=app-password-16-karakter
//   MAIL_FROM="e-Rapor TK IT Al-Hanif <alamat@gmail.com>"
//   APP_RESET_URL=https://dbappscholl.dreandre.web.id/reset   (opsional)
//
// Kalau SMTP belum diisi, modul ini "disabled" dan endpoint reset akan
// menjawab 503 dengan pesan jelas (bukan error 500 yang membingungkan).

const HOST = (process.env.SMTP_HOST || '').trim();
const PORT = parseInt(process.env.SMTP_PORT || '587', 10);
const SECURE = String(process.env.SMTP_SECURE || 'false').toLowerCase() === 'true';
const USER = (process.env.SMTP_USER || '').trim();
const PASS = (process.env.SMTP_PASS || '').trim();
const FROM = (process.env.MAIL_FROM || USER || 'no-reply@localhost').trim();

const enabled = !!(HOST && USER && PASS);

let transporter = null;
if (enabled) {
  transporter = nodemailer.createTransport({
    host: HOST,
    port: PORT,
    secure: SECURE,
    auth: { user: USER, pass: PASS },
    // Gmail/Office365 butuh ini agar tidak dianggap relay terbuka.
    tls: { rejectUnauthorized: false },
  });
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
  if (!enabled || !transporter) {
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
        Jika Anda tidak meminta reset kata sandi, abaikan email ini —
        kata sandi Anda tidak akan berubah.
      </p>
      <hr style="border:none;border-top:1px solid #e2e8f0;margin:24px 0">
      <p style="color:#94a3b8;font-size:11px;margin:0">
        e-Rapor TK IT Al-Hanif Ledeng · email otomatis, jangan dibalas.
      </p>
    </div>
  </div>`;

  try {
    await transporter.sendMail({
      from: FROM,
      to,
      subject: 'Kode Reset Kata Sandi - e-Rapor',
      text: `Halo ${safeName},\n\nKode reset kata sandi Anda: ${code}\n\nKode berlaku ${minutes} menit dan hanya bisa dipakai sekali.\nJika Anda tidak meminta ini, abaikan email ini.\n\ne-Rapor TK IT Al-Hanif Ledeng`,
      html,
    });
    return { sent: true };
  } catch (e) {
    console.error('[mailer] gagal kirim:', e && e.message);
    return { sent: false, reason: (e && e.message) || 'gagal kirim email' };
  }
}

module.exports = { enabled, sendResetCode };

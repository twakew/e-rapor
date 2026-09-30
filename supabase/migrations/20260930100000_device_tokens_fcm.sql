-- ==========================================================
-- DEVICE TOKENS (FCM) — pengganti OneSignal player id
-- ==========================================================
-- Menyimpan token FCM tiap perangkat. Server memakai tabel ini untuk
-- mengirim push notification via Firebase Cloud Messaging.
--
-- Jalankan:
--   psql -U postgres -d dbappscholl -f device_tokens.sql

CREATE TABLE IF NOT EXISTS device_tokens (
  token       TEXT PRIMARY KEY,
  user_id     TEXT,                       -- users.id / nis siswa (bisa null)
  platform    TEXT DEFAULT 'android',     -- 'android' | 'ios'
  updated_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS device_tokens_user_id_idx ON device_tokens (user_id);

// Event bus sederhana untuk realtime (SSE).
// Setiap klien SSE yang terhubung disimpan sebagai response object.
// Saat ada mutasi data (insert/update/delete/upsert), server mem-broadcast
// sinyal kecil ke semua klien -> aplikasi langsung refresh tanpa polling.
//
// ponytail: cukup untuk 1 instance lokal. Kalau nanti multi-instance,
// pindah ke Redis pub/sub.

const clients = new Set();

function addClient(res) {
  clients.add(res);
  res.on('close', () => clients.delete(res));
}

// type: 'insert' | 'update' | 'delete' | 'upsert'
// table: nama tabel yang berubah (students, teachers, announcements, dst.)
// actor: id user yang melakukan perubahan (dipakai klien untuk MEMBUANG
//        notifikasi atas aksinya sendiri — jangan beri tahu orang yang
//        baru saja menekan Simpan).
function broadcast(type, table, actor) {
  if (clients.size === 0) return;
  const payload = `data: ${JSON.stringify({
    type,
    table,
    actor: actor || null,
    at: Date.now(),
  })}\n\n`;
  for (const res of clients) {
    try {
      res.write(payload);
    } catch (e) {
      clients.delete(res);
    }
  }
}

function clientCount() {
  return clients.size;
}

module.exports = { addClient, broadcast, clientCount };

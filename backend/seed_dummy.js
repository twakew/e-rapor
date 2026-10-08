// Seed data dummy: 30 siswa & 10 guru (total, mempertahankan data existing).
// Idempotent: pakai ON CONFLICT agar aman dijalankan berulang.
const db = require('./db');

const studentNames = [
  'Ahmad Fauzi', 'Aisyah Putri', 'Bilal Fachrul', 'Calista Ramis', 'Daffa Hafiz',
  'Fatimah Az-Zahra', 'Ghazwan Alfarizi', 'Hafizha Naila', 'Ibrahim Malik', 'Jasmine Aulia',
  'Khalid Zaidan', 'Laila Nur Hasanah', 'Muhammad Rizky', 'Nadia Salsabila', 'Omar Abdurrahman',
  'Putri Amelia', 'Qanita Zahra', 'Rafi Athallah', 'Salma Kamila', 'Taufik Hidayat',
  'Umar Faruq', 'Vania Kirana', 'Wafiq Azizah', 'Yusuf Hamdan', 'Zahra Alifah',
  'Adzkia Putri', 'Bintang Ramadhan', 'Cahaya Mutiara', 'Dzakwan Arif', 'Elsa Nurhaliza',
];

// Kelas TKA & TKB, rombel A/B, batch 2024/2025
const studentRows = studentNames.map((name, i) => {
  const nis = String(1001 + i);
  const gender = /Aisyah|Calista|Fatimah|Hafizha|Jasmine|Laila|Nadia|Putri|Qanita|Salma|Vania|Wafiq|Zahra|Adzkia|Cahaya|Elsa/.test(name)
    ? 'Perempuan' : 'Laki-laki';
  const klass = i % 2 === 0 ? 'TKA' : 'TKB';
  const rombel = i % 4 < 2 ? 'A' : 'B';
  const batch = i < 16 ? '2024' : '2025';
  const father = 'Bapak ' + name.split(' ')[0];
  const mother = 'Ibu ' + name.split(' ').slice(-1)[0];
  return {
    nis, name, gender,
    // NIK dummy 16 digit (pola: 32730 + 11 digit unik per siswa).
    nik: `32730${String(1000000000 + i * 7919).slice(0, 11)}`,
    birth_place: 'Bandung',
    birth_date: `20${18 + (i % 4)}-0${(i % 9) + 1}-1${i % 9}`,
    religion: 'Islam',
    address: `Jl. Pendidikan No. ${i + 1}`,
    rt: String((i % 8) + 1), rw: String((i % 5) + 1),
    village: 'Ledeng',
    class: klass, rombel, batch,
    curriculum: 'Merdeka',
    school_of_origin: i % 3 === 0 ? 'TK Pertiwi' : '-',
    status: 'Aktif',
    child_number: (i % 3) + 1,
    father_name: father, father_job: 'Karyawan Swasta', father_phone: `0812${String(1000000 + i * 137).slice(0, 7)}`,
    mother_name: mother, mother_job: 'Ibu Rumah Tangga', mother_phone: `0813${String(2000000 + i * 173).slice(0, 7)}`,
    parent_phone: `0812${String(1000000 + i * 137).slice(0, 7)}`,
    parent_address: `Jl. Pendidikan No. ${i + 1}, Ledeng`,
    parent_district: 'Cidadap', parent_city: 'Bandung', parent_province: 'Jawa Barat',
  };
});

const teacherNames = [
  ['Siti Rahayu', 'Perempuan', 'Wali Kelas', 'Tematik', 'TKA', 'A'],
  ['Budi Hartono', 'Laki-laki', 'Guru Mapel', 'Agama', null, null],
  ['Nur Aisyah', 'Perempuan', 'Wali Kelas', 'Tematik', 'TKB', 'A'],
  ['Ahmad Subarjo', 'Laki-laki', 'Guru Mapel', 'Olahraga', null, null],
  ['Dewi Lestari', 'Perempuan', 'Guru Kelas', 'Bahasa', null, null],
  ['Hendra Wijaya', 'Laki-laki', 'Guru Mapel', 'Seni', null, null],
  ['Rina Marlina', 'Perempuan', 'Guru Kelas', 'Kognitif', null, null],
  ['Slamet Riyadi', 'Laki-laki', 'Guru Mapel', 'Komputer', null, null],
  ['Yuni Kartika', 'Perempuan', 'Guru Kelas', 'Sosial Emosional', null, null],
  ['Agus Pratama', 'Laki-laki', 'Guru Mapel', 'Fisik Motorik', null, null],
];

const teacherRows = teacherNames.map((t, i) => {
  const [name, gender, role, subject, wali, rombel] = t;
  return {
    nip: `19${75 + (i % 20)}0${(i % 9) + 1}${String(10 + i)}200${(i % 9) + 1}0${i % 9}${(i % 9) + 1}00${i % 9 ? i : 1}`,
    nik: `32730${String(1000000000 + i * 7919).slice(0, 10)}`,
    name, gender,
    birth_place: 'Bandung',
    birth_date: `19${75 + (i % 20)}-0${(i % 9) + 1}-1${i % 9}`,
    religion: 'Islam',
    address: `Jl. Guru No. ${i + 1}, Ledeng`,
    last_education: 'S1', major: subject, university: 'UPI Bandung',
    role, subject,
    start_date: `20${10 + (i % 10)}-07-01`,
    employment_status: i % 2 === 0 ? 'GTY' : 'GTT',
    rank_grade: '-', npwp: '-',
    marital_status: i % 3 === 0 ? 'Belum Menikah' : 'Menikah',
    number_of_dependents: i % 3,
    phone: `0819${String(3000000 + i * 211).slice(0, 7)}`,
    email: name.toLowerCase().replace(/[^a-z]/g, '.') + '@alhanif.sch.id',
    wali_kelas: wali, rombel_wali: rombel,
    angkatan_wali: wali ? '2024' : null,
    status: 'Aktif',
    title_front: '', title_back: 'S.Pd.',
  };
});

(async () => {
  const client = await db.pool.connect();
  try {
    await client.query('BEGIN');

    // === SISWA ===
    let insS = 0;
    for (const s of studentRows) {
      const cols = Object.keys(s);
      const vals = cols.map((_, i) => `$${i + 1}`).join(',');
      const upd = cols.filter(c => c !== 'nis').map(c => `${c}=EXCLUDED.${c}`).join(',');
      const r = await client.query(
        `INSERT INTO students (${cols.join(',')}) VALUES (${vals})
         ON CONFLICT (nis) DO UPDATE SET ${upd} RETURNING (xmax = 0) AS inserted`,
        cols.map(c => s[c])
      );
      if (r.rows[0].inserted) insS++;
    }

    // === GURU ===
    let insT = 0;
    for (const t of teacherRows) {
      const cols = Object.keys(t);
      const vals = cols.map((_, i) => `$${i + 1}`).join(',');
      const upd = cols.filter(c => c !== 'nip').map(c => `${c}=EXCLUDED.${c}`).join(',');
      const r = await client.query(
        `INSERT INTO teachers (${cols.join(',')}) VALUES (${vals})
         ON CONFLICT (nip) DO UPDATE SET ${upd} RETURNING (xmax = 0) AS inserted`,
        cols.map(c => t[c])
      );
      if (r.rows[0].inserted) insT++;
    }

    await client.query('COMMIT');

    const sCnt = await db.query(`SELECT count(*) FROM students`);
    const tCnt = await db.query(`SELECT count(*) FROM teachers`);
    console.log(`Siswa ditambah: ${insS} baru. TOTAL siswa: ${sCnt.rows[0].count}`);
    console.log(`Guru ditambah: ${insT} baru. TOTAL guru: ${tCnt.rows[0].count}`);
    process.exit(0);
  } catch (e) {
    await client.query('ROLLBACK');
    console.error('GAGAL:', e.message);
    process.exit(1);
  } finally {
    client.release();
  }
})();

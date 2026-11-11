const jwt = require('jsonwebtoken');
require('dotenv').config();

const verifyToken = (req, res, next) => {
  const token = req.headers['authorization'];
  if (!token) return res.status(403).json({ error: 'No token provided' });

  // Token usually comes as 'Bearer <token>'
  const tokenString = token.split(' ')[1] || token;

  jwt.verify(tokenString, process.env.JWT_SECRET, (err, decoded) => {
    if (err) return res.status(401).json({ error: 'Unauthorized' });
    req.userId = decoded.id; // user id from JWT
    req.userEmail = decoded.email;
    req.userNis = decoded.nis;    // diisi untuk token siswa (login NIS)
    req.tokenRole = decoded.role; // 'User' untuk token siswa, undefined utk staf
    // Klaim mentah + waktu terbit, dipakai middleware perpanjangan sesi
    // bergulir di routes/api.js (butuh iat untuk tahu umur token, dan klaim
    // asli untuk menerbitkan token pengganti yang setara).
    req.tokenClaims = decoded;
    req.tokenIat = decoded.iat;
    next();
  });
};

module.exports = { verifyToken };

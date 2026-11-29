import bcrypt from 'bcryptjs';
import { Pool } from 'pg';
const pool = new Pool({ connectionString: process.env.DB_URL, ssl: { rejectUnauthorized: false } });
const users = [
  ['admin', 'مدير النظام', 'admin@lunzera.app', 'Admin@2026'],
  ['staff', 'موظف', 'staff@lunzera.app', 'Staff@2026'],
  ['courier', 'مندوب توصيل', 'courier@lunzera.app', 'Courier@2026'],
  ['customer', 'عميل تجريبي', 'customer@lunzera.app', 'Customer@2026'],
];
for (const [userType, fullName, email, password] of users) {
  const hash = await bcrypt.hash(password, 12);
  await pool.query(
    `INSERT INTO users (full_name, email, password_hash, user_type, is_active)
     VALUES ($1,$2,$3,$4,TRUE)
     ON CONFLICT (email) DO UPDATE SET password_hash=EXCLUDED.password_hash, is_active=TRUE`,
    [fullName, email, hash, userType],
  );
  console.log('USER:', email, '/', password);
}
await pool.end();

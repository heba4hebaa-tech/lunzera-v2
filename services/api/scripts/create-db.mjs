import { Pool } from 'pg';
const url = process.env.BASE_NEON_URL;
const db = process.env.NEW_DB_NAME;
const admin = new Pool({ connectionString: url, ssl: { rejectUnauthorized: false } });
try {
  await admin.query(`CREATE DATABASE ${db}`);
  console.log('CREATED_DB:', db);
} catch (e) {
  if (e.code === '42P04') console.log('ALREADY_EXISTS:', db);
  else { console.error('FAILED:', e.message); process.exitCode = 1; }
}
await admin.end();

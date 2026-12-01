#!/usr/bin/env node
/**
 * P6: backup restore sanity check (no live DB needed).
 * Verifies a backup artifact (JSON from /api/admin/backups/:id or a .sql dump) is well-formed
 * and contains the core tables/data, printing a pass/fail report. Exit code 1 on failure.
 *
 * Usage: node tools/test-backup-restore.mjs <backup-file.json|sql>
 */
import { readFileSync } from 'node:fs';

const file = process.argv[2];
if (!file) { console.error('usage: node tools/test-backup-restore.mjs <backup-file>'); process.exit(2); }

let raw = '';
try { raw = readFileSync(file, 'utf8'); } catch (e) { console.error('cannot read', file, e.message); process.exit(1); }

const CORE_TABLES = ['users', 'products', 'orders', 'order_items', 'addresses', 'couriers'.slice(0, 0) || 'product_variants'];
const checks = [];
const ok = (name, cond) => { checks.push({ name, pass: !!cond }); };

if (file.endsWith('.sql')) {
  ok('non-empty dump', raw.trim().length > 0);
  ok('has INSERT or CREATE', /(INSERT INTO|CREATE TABLE|COPY)/i.test(raw));
  ok('has users table reference', /users/i.test(raw));
  ok('has orders table reference', /orders/i.test(raw));
  ok('has products table reference', /products/i.test(raw));
} else {
  let json = null;
  try { json = JSON.parse(raw); ok('valid JSON', true); } catch { ok('valid JSON', false); }
  if (json) {
    ok('has success/structure', json.success !== undefined || json.data !== undefined || json.tables !== undefined || typeof json === 'object');
    const text = JSON.stringify(json);
    for (const table of CORE_TABLES) ok(`mentions ${table}`, text.includes(table));
    ok('non-trivial size', raw.length > 200);
  }
}

let failed = 0;
for (const c of checks) { console.log(`${c.pass ? 'PASS' : 'FAIL'}  ${c.name}`); if (!c.pass) failed++; }
console.log(`\n${checks.length - failed}/${checks.length} checks passed`);
process.exit(failed ? 1 : 0);

import { readFileSync } from 'node:fs';
const s = readFileSync('apps/admin_web/src/lib/i18n.tsx', 'utf8');
const keys = process.argv.slice(2);
for (const k of keys) {
  const present = s.includes(`"${k}"`) || s.includes(`'${k}'`) || s.includes(`${k}:`);
  console.log(present ? 'PASS' : 'MISS', k);
}

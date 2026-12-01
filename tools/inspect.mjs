import { readFileSync } from 'node:fs';
const s = readFileSync(process.argv[2], 'utf8');
const needle = process.argv[3] ?? 'await notifyRoles';
const k = s.indexOf(needle);
console.log(JSON.stringify(s.slice(k, k + 90)));

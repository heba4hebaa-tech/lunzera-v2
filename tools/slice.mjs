import { readFileSync } from 'node:fs';
const s = readFileSync(process.argv[2], 'utf8');
const i = s.indexOf(process.argv[3]);
const n = Number(process.argv[4] || 200);
const p = Number(process.argv[5] || 100);
console.log(JSON.stringify(s.slice(Math.max(0, i - p), i + n)));

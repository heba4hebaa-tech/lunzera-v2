import { readFileSync } from 'node:fs';
const s = readFileSync(process.argv[2], 'utf8');
// grab single-quoted and backtick-no-substitution literals roughly
const re = /'([^'\\\n]*)'/g;
let m; const out = [];
while ((m = re.exec(s))) { if (m[1].length >= 2) out.push(m[1]); }
console.log(out.slice(0, 40).map((x) => JSON.stringify(x)).join('\n'));

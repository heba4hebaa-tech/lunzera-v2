import { readFileSync } from 'node:fs';

// Files created by subagents that contain Arabic — verify no mojibake survives.
const files = process.argv.slice(2);
const FFFD = '\uFFFD';
// Mojibake markers: Latin-1 renderings of UTF-8 Arabic, re-encoded. '?' runs inside strings, etc.
const suspicious = /(\?\?)|([ÃÂ][^\s])|([¤¦¢£§®©¬¨¯´¸º¿])/;

let bad = 0;
for (const f of files) {
  let s = '';
  try { s = readFileSync(f, 'utf8'); } catch { continue; }
  if (s.includes(FFFD)) { console.log('FFFD', f); bad++; continue; }
  const lines = s.split(/\n/);
  lines.forEach((line, i) => {
    if (suspicious.test(line)) { console.log('SUSPECT', `${f}:${i + 1}`, JSON.stringify(line.slice(0, 140))); bad++; }
  });
}
console.log('scanned', files.length, 'files; issues:', bad);

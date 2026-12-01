import { readFileSync } from 'node:fs';
const [file, ...words] = process.argv.slice(2);
const s = readFileSync(file, 'utf8');
for (const w of words) console.log(JSON.stringify({ file, w, found: s.includes(w) }));
console.log('hasFFFD', s.includes('\uFFFD'));
// detect common mojibake markers produced by Latin-1<->UTF-8 round trips
const moji = s.match(/(?:\u00C3|\u00C2|\u00D8|\u00D9)[\x80-\xBF]/g);
console.log('mojibakeMarkers', moji ? moji.length : 0);

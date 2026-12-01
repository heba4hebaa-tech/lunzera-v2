import { readFileSync } from 'node:fs';

const checks = [
  ['services/api/src/alerts.ts', 'تنبيه'],
  ['services/api/src/alerts.ts', 'متوفر'],
  ['services/api/src/order-notifications.ts', 'طلب جديد'],
  ['services/api/src/routes.payments.ts', 'دفع'],
  ['services/api/src/routes.crm.ts', 'العميل غير موجود'],
  ['services/api/src/routes.payments.ts', 'مدفوعات'],
];

for (const [file, needle] of checks) {
  let content = '';
  try { content = readFileSync(file, 'utf8'); } catch (e) { console.log('READ FAIL', file, e.message); continue; }
  const hasFFFD = content.includes('\uFFFD');
  console.log(JSON.stringify({ file, needle, found: content.includes(needle), hasFFFD }));
}

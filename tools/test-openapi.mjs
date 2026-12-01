import { setTimeout as sleep } from 'node:timers/promises';
process.env.DATABASE_URL = process.env.DATABASE_URL || 'postgresql://u:p@127.0.0.1:1/none';
process.env.JWT_SECRET = process.env.JWT_SECRET || 'x'.repeat(40);
process.env.NODE_ENV = 'test';

const { createApp } = await import('../services/api/dist/app.js');
const app = createApp();
const server = app.listen(0, async () => {
  const { port } = server.address();
  const base = `http://127.0.0.1:${port}/api`;
  for (const p of ['/openapi.json', '/docs', '/ready', '/auth/otp/request']) {
    try {
      const init = p === '/auth/otp/request' ? { method: 'POST', headers: { 'content-type': 'application/json' }, body: '{}' } : undefined;
      const r = await fetch(base + p, init);
      const t = await r.text();
      console.log(p, r.status, t.slice(0, 80));
    } catch (e) { console.log(p, 'ERR', e.message); }
  }
  await sleep(50);
  server.close(() => process.exit(0));
});

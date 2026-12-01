process.env.DATABASE_URL = process.env.DATABASE_URL || 'postgresql://u:p@127.0.0.1:1/none';
process.env.JWT_SECRET = process.env.JWT_SECRET || 'x'.repeat(40);
process.env.NODE_ENV = 'test';
const { createApp } = await import('../services/api/dist/app.js');
const app = createApp();
const stack = (app._router && app._router.stack) || [];
stack.forEach((layer, i) => {
  const name = layer.name || (layer.handle && layer.handle.name) || '';
  const regexp = layer.regexp ? layer.regexp.source : '';
  // count sub-routes inside mounted routers
  const sub = (layer.handle && layer.handle.stack) ? layer.handle.stack.length : 0;
  const subUses = (layer.handle && layer.handle.stack) ? layer.handle.stack.filter((l) => !l.route).length : 0;
  console.log(i, name, 'mountRe=', regexp, 'subroutes=', sub, 'subUses=', subUses);
});

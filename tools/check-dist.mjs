import { readFileSync } from 'node:fs';
const s = readFileSync(process.argv[2] || 'services/api/dist/app.js', 'utf8');
console.log('app-level openapi', s.includes("app.get('/api/openapi.json'"));
console.log('openapiRouter mount', s.includes('openapi_1.openapiRouter'));
console.log('idx', s.indexOf("app.get('/api/openapi.json'"));

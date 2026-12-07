'use strict';
// HEALTHCHECK sans curl/wget dans l'image : on utilise node lui-même.
const http = require('node:http');
const req = http.get({ host: '127.0.0.1', port: process.env.PORT || 3000, path: '/healthz', timeout: 2000 },
  (res) => process.exit(res.statusCode === 200 ? 0 : 1));
req.on('error', () => process.exit(1));
req.on('timeout', () => { req.destroy(); process.exit(1); });

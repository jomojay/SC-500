// Pathfinder Case API stub for Day 13. No dependencies, nothing secret is ever returned.
const http = require('http');
const port = process.env.PORT || 8080;

http.createServer((req, res) => {
  const url = new URL(req.url, 'http://localhost');
  res.setHeader('Content-Type', 'application/json');
  res.setHeader('X-Content-Type-Options', 'nosniff');
  res.setHeader('Cache-Control', 'no-store');

  // Excluded from Easy Auth so App Gateway / App Service health probes work.
  if (url.pathname === '/health') {
    res.writeHead(200);
    return res.end(JSON.stringify({ status: 'ok' }));
  }

  // Easy Auth injects these headers only after it validated the caller's token.
  const caller = req.headers['x-ms-client-principal-name'] || req.headers['x-ms-client-principal-id'] || 'unknown';
  const cfg = process.env.PATHFINDER_SYNTHETIC_CONFIG || '';
  const kvResolved = cfg.length > 0 && !cfg.startsWith('@Microsoft.KeyVault');

  res.writeHead(200);
  res.end(JSON.stringify({
    app: 'pathfinder-case-api',
    path: url.pathname,
    caller,
    keyVaultReferenceResolved: kvResolved // true/false only - never the value
  }));
}).listen(port, () => console.log(`pathfinder-case-api listening on ${port}`));

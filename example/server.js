// Example app of the Pterodactyl Nginx Node.js Egg. Replace it with your own:
// upload your project into app/ or set GIT_REPO and reinstall the server.
const http = require('node:http');

// The egg passes the port in PORT. Behind nginx this is the internal port (NODE_PORT).
const port = Number(process.env.PORT) || 3000;

const server = http.createServer((req, res) => {
  const page = `<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>It works!</title>
</head>
<body style="font-family: system-ui, sans-serif; max-width: 40rem; margin: 4rem auto; padding: 0 1rem;">
  <h1>It works!</h1>
  <p>This page comes from the example app in <code>app/server.js</code>, running on Node.js ${process.version}.</p>
  <p>Replace it with your own app: upload it into <code>app/</code> or set <code>GIT_REPO</code> and reinstall the server.</p>
</body>
</html>
`;
  res.writeHead(200, { 'Content-Type': 'text/html; charset=utf-8' });
  res.end(page);
});

server.listen(port, () => {
  console.log(`[App] Example app listening on port ${port}`);
});

// Stop cleanly when the server is stopped in the panel
for (const signal of ['SIGINT', 'SIGTERM']) {
  process.on(signal, () => {
    console.log(`[App] ${signal} received, shutting down`);
    server.close(() => process.exit(0));
    server.closeAllConnections();
  });
}

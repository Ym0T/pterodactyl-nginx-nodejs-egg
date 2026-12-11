# nginx Module

Starts nginx and your Node.js app as the last module and keeps both running until the server stops.

## Features

- **Server mode** (`APP_MODE=server`): starts your app with `STARTUP_CMD` on the internal port `NODE_PORT` and lets nginx forward all requests from the server port to it
- **Static mode** (`APP_MODE=static`): nginx serves the build output in `app/<STATIC_DIR>`, no Node.js process keeps running
- **Without nginx** (`NGINX_STATUS=0`): the app listens on the server port itself
- Starts nginx once the app listens, and detects whether it listens on IPv4 or only on `::1` (`localhost`)
- Warns if the app doesn't listen on its port, and without nginx if it only listens on localhost
- Stops both cleanly: the panel's stop signal reaches nginx and the app, if one of them exits the other one is stopped too
- Checks the nginx configuration before starting and shows the errors
- Passes the real visitor IP on to your app, also behind Cloudflare and your own proxies (see [Real visitor IP](#real-visitor-ip))

## Configuration

| Env Variable        | Default                | Description |
|---------------------|------------------------|-------------|
| `APP_MODE`          | `server`               | `server` or `static` |
| `STARTUP_CMD`       | `npm start`            | Command that starts the app in `app/` |
| `NODE_PORT`         | `3000`                 | Internal port of the app behind nginx, passed as `PORT` |
| `STATIC_DIR`        | `dist`                 | Build output that nginx serves in static mode, relative to `app/` |
| `NGINX_STATUS`      | `1`                    | `0` = no nginx, the app gets the server port |
| `NGINX_TRUSTED_IPS` | ``                     | Your own proxies in front of nginx (IPs or CIDR ranges, comma or space separated) |
| `APP_START_TIMEOUT` | `60`                   | Seconds to wait for the app to listen |
| `STOP_TIMEOUT`      | `25`                   | Seconds the app gets to shut down before it is terminated |
| `NGINX_CONF`        | `/home/container/nginx/nginx.conf` | nginx main configuration |

## Ports

| Mode | nginx listens on | The app gets `PORT` = |
|------|------------------|-----------------------|
| Server mode with nginx | Server port (set by the panel) | `NODE_PORT` (internal, e.g. `3000`) |
| Server mode without nginx | – | Server port |
| Static mode | Server port | – (no app process) |

`SERVER_PORT` is set to the same value as `PORT` for the app, so apps written for other Pterodactyl Node.js eggs work unchanged. `HOSTNAME` is set to `0.0.0.0`: Docker sets it to the container's host name, and the Next.js standalone server would listen only on the container IP, out of nginx's reach.

## Generated files

On every start the module writes these files that nginx includes. Don't edit them, they are overwritten:

- `tmp/node-upstream.conf`: the upstream `node_app` with the address and port of your app
- `tmp/node-mode.conf`: the `location` blocks of `nginx/snippets/node-server.conf` or `nginx/snippets/node-static.conf`
- `nginx/conf.d/trusted_real_ip.conf`: one `set_real_ip_from` per entry of `NGINX_TRUSTED_IPS`

Your own changes go into `nginx/conf.d/default.conf`, which the auto-updater never overwrites.

## Real visitor IP

nginx passes the visitor IP on to your app in `X-Real-IP` and `X-Forwarded-For`. For requests from a trusted address it takes the visitor IP from `X-Forwarded-For` instead of the connection:

- `127.0.0.1` (Cloudflare Tunnel) and the Docker networks `172.16.0.0/12`: always, set in `nginx/nginx.conf`
- Cloudflare's IP ranges: with the [Cloudflare IPs module](../cloudflare_ips/README.md) (`CLOUDFLARE_IPS_STATUS=1`), in `nginx/conf.d/cloudflare_real_ip.conf`
- Your own proxies: `NGINX_TRUSTED_IPS`, in `nginx/conf.d/trusted_real_ip.conf`

Older installs have the real IP lines in the server block of `nginx/conf.d/default.conf` (`real_ip_header CF-Connecting-IP`). The module removes those stock lines on startup, so the global settings apply. Your own `set_real_ip_from` rules in `nginx/conf.d/` stay, but the console warns you: for that server block they replace all of the global ones.

## Example Output

```bash
───────────────────────────────────────────────
[Startup] Starting services
[Startup] Starting the Node.js app: npm start
[Startup] The app gets port 3000 (PORT), nginx forwards the requests from port 25565 to it
[App] Listening on port 3000
[Startup] The app is listening on port 3000.
[Startup] Starting nginx 1.31.0 on port 25565
[Startup] Services successfully launched!
```

## Troubleshooting

- **502 Bad Gateway**: the app doesn't listen on `PORT`. Use `process.env.PORT` in your app
- **`EADDRINUSE`**: the app uses a fixed port that is already taken; use `process.env.PORT`
- **The app exits right away**: the output above the error shows why. Often the build is missing (`BUILD_CMD`) or the start command is wrong
- **`[emerg]` from nginx**: an error in `nginx/conf.d/`. Compare with `nginx/conf.d/default.conf.example`

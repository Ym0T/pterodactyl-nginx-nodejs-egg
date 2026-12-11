# Cloudflare IPs Module

Fetches Cloudflare's official IPv4 and IPv6 ranges on every start and writes them to `nginx/conf.d/cloudflare_real_ip.conf`, before nginx starts. nginx then trusts requests from Cloudflare and passes the real visitor IP on to your app.

## When you need it

- **Cloudflare proxy (orange cloud)** pointing to your server port: yes. Without it, your app sees Cloudflare's IPs instead of the visitors'
- **Cloudflare Tunnel** (`CLOUDFLARED_STATUS=1`): no. The tunnel connects from inside the container (`127.0.0.1`), which nginx always trusts
- **Without nginx** (`NGINX_STATUS=0`): the module skips itself, your app has to handle the proxy headers on its own

## Features

- Runs before nginx starts, so the ranges are always current
- If the download fails, the previous list stays and nginx starts as usual
- Details of every update go to `logs/cloudflare_update.log`

## Configuration

| Env Variable            | Default | Description |
|-------------------------|---------|-------------|
| `CLOUDFLARE_IPS_STATUS` | `0`     | `1`: fetch Cloudflare's IP ranges on every start |

Further proxies of your own go into `NGINX_TRUSTED_IPS`, see the [nginx module](../nginx/README.md#real-visitor-ip).

## Example Output

```bash
───────────────────────────────────────────────
[Cloudflare-IPs] Updating Cloudflare IP ranges
[Cloudflare-IPs] Updated /home/container/nginx/conf.d/cloudflare_real_ip.conf (22 CIDR ranges).
```

## Notes

- Turning the module off again doesn't remove `nginx/conf.d/cloudflare_real_ip.conf`. Delete that file if nginx should no longer trust Cloudflare

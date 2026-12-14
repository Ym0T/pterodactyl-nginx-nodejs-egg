<div align="center">

# 🟩 Pterodactyl Nginx Node.js Egg

**A Pterodactyl Egg for Node.js web applications behind nginx, with npm, pnpm, Yarn and Bun, Git deployment, cron jobs, SSL certificates, Cloudflare Tunnel and signed auto-updates.**

[![Latest Release](https://img.shields.io/github/v/release/Ym0T/pterodactyl-nginx-nodejs-egg?style=for-the-badge&logo=github&color=2ea44f)](https://github.com/Ym0T/pterodactyl-nginx-nodejs-egg/releases)
[![License](https://img.shields.io/badge/license-MIT-blue?style=for-the-badge)](LICENSE)
[![Stars](https://img.shields.io/github/stars/Ym0T/pterodactyl-nginx-nodejs-egg?style=for-the-badge&logo=github&color=yellow)](https://github.com/Ym0T/pterodactyl-nginx-nodejs-egg/stargazers)
[![Last Commit](https://img.shields.io/github/last-commit/Ym0T/pterodactyl-nginx-nodejs-egg?style=for-the-badge)](https://github.com/Ym0T/pterodactyl-nginx-nodejs-egg/commits/main)

[![Docker Image](https://img.shields.io/badge/ghcr.io-ym0t%2Fpterodactyl--nginx--nodejs--egg-2496ED?style=for-the-badge&logo=docker&logoColor=white)](https://github.com/Ym0T/pterodactyl-nginx-nodejs-egg/pkgs/container/pterodactyl-nginx-nodejs-egg)
[![Pterodactyl](https://img.shields.io/badge/Pterodactyl-Egg-0E4688?style=for-the-badge)](https://pterodactyl.io)
[![Nginx](https://img.shields.io/badge/Nginx-009639?style=for-the-badge&logo=nginx&logoColor=white)](https://nginx.org)
[![Node.js](https://img.shields.io/badge/Node.js-22%20%7C%2024%20%7C%2026-5FA04E?style=for-the-badge&logo=nodedotjs&logoColor=white)](#docker-images)
[![Architecture](https://img.shields.io/badge/arch-amd64%20%7C%20arm64-555555?style=for-the-badge&logo=linux&logoColor=white)](#docker-images)

</div>

<br>

## Table of Contents
- [Features](#features)
- [How it works](#how-it-works)
- [Docker Images](#docker-images)
- [Installation](#installation)
- [Framework Settings](#framework-settings)
- [Environment Variables](#environment-variables)
- [Using the Port](#using-the-port)
- [Static Mode](#static-mode)
- [Without nginx](#without-nginx)
- [Real Visitor IP](#real-visitor-ip)
- [Auto-Update System](#auto-update-system)
- [Git Module](#git-module)
- [Cronjob](#cronjob)
- [SSL Certificate with Certbot](#ssl-certificate-with-certbot)
- [Cloudflared Tunnel Tutorial](#-cloudflared-tunnel-tutorial)
- [Log Cleaner Module](#log-cleaner-module)
- [Project Structure](#project-structure)
- [Notes](#notes)
- [Contributors](#-contributors)
- [License](#license)

<br>

## Features

- 🟩 **Node.js 22, 24 and 26**: official releases, with npm, pnpm and Yarn (through Corepack) and Bun
- 🌐 **nginx in front of your app**: WebSockets, gzip, streaming, real visitor IPs behind Cloudflare, HTTPS with your own certificate
- 🧩 **Two modes**: server mode for apps with their own server (Express, Next.js, Nuxt, NestJS, ...), static mode for builds (Vite, React, Vue, Angular, Astro, ...)
- 📦 **Dependencies and build on startup**: package manager detected from your project, install skipped when nothing changed
- 🔄 **Auto-Update**: Automatically checks for and applies signed updates via the open-source [GitHub Version API](https://github.com/Ym0T/github-version-api)
- 🌱 **Git Module**: Clones your app on installation and runs `git pull` on every start
- ⏰ **Cronjob**: Built-in cron engine for scheduled tasks
- 🔐 **Certbot**: Let's Encrypt certificates via DNS-01 challenge
- 🌐 **Cloudflare Tunnel**: Secure tunnel with token validation
- 🛡️ **Real visitor IP**: Cloudflare's IP ranges updated automatically, your own proxies through `NGINX_TRUSTED_IPS`
- 🧹 **LogCleaner**: Cleans `/tmp` and old logs on startup
- 🖥️ **Multi-arch support**: AMD64 & ARM64

<br>

## How it works

```
                       ┌──────────────────── container ────────────────────┐
 Browser ── server ──► │ nginx ── 127.0.0.1:NODE_PORT ──► your Node.js app │
            port       │   └── static mode: serves app/dist itself         │
                       └───────────────────────────────────────────────────┘
```

On every start the egg runs, in this order: log cleanup, auto-update, `git pull`, Certbot, Cloudflare IPs, Cloudflare Tunnel and cron (each if enabled), the dependency install and your build command. Then it starts your app, waits until it listens, and starts nginx in front of it.

nginx listens on the port of your server allocation. Your app listens on an internal port (`NODE_PORT`, default `3000`) that it gets in the `PORT` environment variable. You don't need a second allocation for it.

<br>

## Docker Images

All images are published to the GitHub Container Registry and support **AMD64** and **ARM64**. They are rebuilt automatically when a new Node.js, nginx, Bun or cloudflared release is out.

| Node.js | Image | Status |
|---------|-------|--------|
| 26 | `ghcr.io/ym0t/pterodactyl-nginx-nodejs-egg:26-latest` | ✅ Active LTS |
| 24 | `ghcr.io/ym0t/pterodactyl-nginx-nodejs-egg:24-latest` | ✅ Maintenance LTS until April 2028 (default) |
| 22 | `ghcr.io/ym0t/pterodactyl-nginx-nodejs-egg:22-latest` | ☑️ Maintenance LTS until April 2027 |

[Node.js release schedule](https://nodejs.org/en/about/previous-releases)

To change the Node.js version, select another image in the **Startup** tab and restart. The dependencies are reinstalled automatically, so native addons match the new version.

<br>

## Installation

1. Download the egg file (`egg-nginx-nodejs.json`)
2. In your Pterodactyl panel, navigate to **Nests** in the sidebar
3. Import the egg under **Import Egg**
4. Create a new server and select the **Pterodactyl Nginx Node.js Egg**
5. Choose the Docker image with your Node.js version
6. Set `GIT_REPO` to your repository, or leave it empty: then an example app is installed into `app/` that you can replace with your own files
7. Set the start command, the build command and the app mode for your framework, see below

<br>

## Framework Settings

Your app lives in `app/`. All commands run there.

### Server mode (`APP_MODE=server`)

| Framework | Build Command (`BUILD_CMD`) | Start Command (`STARTUP_CMD`) |
|-----------|-----------------------------|-------------------------------|
| Express, Fastify, Koa, plain Node.js | – | `npm start` or `node server.js` |
| NestJS | `npm run build` | `node dist/main` |
| Next.js | `npm run build` | `npm start` |
| Nuxt | `npm run build` | `node .output/server/index.mjs` |
| SvelteKit (`adapter-node`) | `npm run build` | `node build` |
| Astro (`@astrojs/node`, standalone) | `npm run build` | `node ./dist/server/entry.mjs` |
| React Router / Remix | `npm run build` | `npm start` |
| Bun | – | `bun run start` or `bun server.ts` |

### Static mode (`APP_MODE=static`)

| Framework | Build Command (`BUILD_CMD`) | Static Folder (`STATIC_DIR`) |
|-----------|-----------------------------|------------------------------|
| Vite (React, Vue, Svelte, ...) | `npm run build` | `dist` |
| Create React App | `npm run build` | `build` |
| Angular | `npm run build` | `dist/<project>/browser` |
| Astro | `npm run build` | `dist` |
| Next.js (`output: 'export'`) | `npm run build` | `out` |
| Nuxt (`nuxi generate`) | `npx nuxi generate` | `.output/public` |
| Docusaurus | `npm run build` | `build` |
| VitePress | `npm run docs:build` | `docs/.vitepress/dist` |

With pnpm, Yarn or Bun use their commands instead (`pnpm build`, `yarn build`, `bun run build`). The install itself is done by the egg (or by your own `INSTALL_CMD`), see [modules/node](modules/node/README.md).

<br>

## Environment Variables

### Application Settings

| Variable | Default | Description |
|----------|---------|-------------|
| `STARTUP_CMD` | `npm start` | Command that starts your app in `app/` |
| `BUILD_CMD` | `` | Runs on every start after the install, e.g. `npm run build`. Empty = no build |
| `APP_MODE` | `server` | `server`: your app runs its own server behind nginx. `static`: nginx serves `STATIC_DIR` |
| `STATIC_DIR` | `dist` | Build output inside `app/` that nginx serves in static mode |
| `STATIC_FALLBACK` | `spa` | Static mode: `spa` = unknown paths get `index.html`, `404` = they get your `404.html` with status 404 |
| `STATIC_CACHE_DIRS` | `` | Static mode: folders with hashed file names that browsers may cache for a year, e.g. `assets` |
| `NODE_PORT` | `3000` | Internal port of your app behind nginx (passed as `PORT`) |
| `NGINX_STATUS` | `1` | `0`: no nginx, your app listens on the server port itself |
| `NGINX_TRUSTED_IPS` | `` | Your own reverse proxies in front of nginx (IPs or CIDR ranges), see [Real Visitor IP](#real-visitor-ip) |
| `NODE_INSTALL` | `1` | Install the dependencies on startup |
| `INSTALL_CMD` | `` | Own install command, e.g. `npm ci --ignore-scripts`. Empty = detected automatically |
| `NODE_ENV` | `production` | Environment of your app |
| `GIT_REPO` | `` | Git repository that gets cloned into `app/` on installation (optional) |
| `GIT_BRANCH` | `` | Branch to clone and pull, empty for the default branch |
| `USERNAME` | `` | Git username for private repositories |
| `ACCESS_TOKEN` | `` | Git access token for private repositories |

### Module Settings

| Variable | Default | Description |
|----------|---------|-------------|
| `AUTOUPDATE_STATUS` | `1` | Enable auto-update checking |
| `AUTOUPDATE_FORCE` | `1` | Apply updates automatically (enabled by default) |
| `GIT_STATUS` | `0` | Update `app/` from Git on every start |
| `GIT_RESET` | `0` | `1`: match the remote branch exactly, also after a force push (discards local changes to tracked files) |
| `CRON_STATUS` | `0` | Enable the cron engine |
| `CRON_CONFIG_FILE` | `/home/container/crontab` | Path to your crontab |
| `CERTBOT_STATUS` | `0` | Request a Let's Encrypt certificate on startup |
| `CERTBOT_EMAIL` | `` | Email address for Let's Encrypt |
| `CERTBOT_DOMAIN` | `` | Domain for the certificate |
| `CERTBOT_STAGING` | `0` | Use the Let's Encrypt staging server for testing |
| `CERTBOT_FORCE_RENEWAL` | `0` | Renew the certificate even if it is still valid |
| `CLOUDFLARED_STATUS` | `0` | Enable Cloudflare Tunnel |
| `CLOUDFLARED_TOKEN` | `` | Cloudflare Tunnel token |
| `CLOUDFLARE_IPS_STATUS` | `0` | Fetch Cloudflare's IP ranges on startup, for the Cloudflare proxy (orange cloud) |
| `LOGCLEANER_STATUS` | `1` | Enable log cleanup |

<br>

## Using the Port

Your app has to listen on the port in the `PORT` environment variable. Most frameworks (Next.js, Nuxt, SvelteKit, Astro, React Router, Bun) do that on their own. In your own server code:

**Express:**

```js
const express = require('express');
const app = express();

// nginx passes the real visitor IP and protocol on
app.set('trust proxy', 'loopback');

app.get('/', (req, res) => res.send('Hello from Node.js'));

app.listen(process.env.PORT || 3000);
```

**Fastify** listens on localhost by default. That works behind nginx; without nginx set the host:

```js
await fastify.listen({ port: Number(process.env.PORT) || 3000, host: '0.0.0.0' });
```

**NestJS** (`src/main.ts`):

```ts
await app.listen(process.env.PORT ?? 3000);
```

`SERVER_PORT` is set to the same port as `PORT` for your app, so apps written for other Pterodactyl Node.js eggs work unchanged. `HOSTNAME` is set to `0.0.0.0`, so the Next.js standalone server (`node .next/standalone/server.js`) listens where nginx can reach it.

If the app doesn't listen on its port within 60 seconds, the console shows a warning and nginx answers with `502 Bad Gateway` until it does.

<br>

## Static Mode

Single page applications and static site generators don't need a Node.js process at runtime. Set `APP_MODE` to `static`:

- On every start the dependencies are installed and `BUILD_CMD` builds your site. If the install or the build fails, the previous build stays online
- nginx serves `app/<STATIC_DIR>`, for example `app/dist`
- Clean URLs work: `/about` serves `about.html` if it exists
- Unknown paths fall back to `/index.html`, so client-side routing works on deep links and reloads. Missing files (scripts, stylesheets, images, ...) get a real 404 instead, for example an old `/assets/index-1a2b3c4d.js` that a browser tab from before the last deploy still asks for
- Static site generators with their own `404.html` (Astro, VitePress, Docusaurus, Next.js export, ...): set `STATIC_FALLBACK` to `404`, then unknown paths get that page with status 404
- HTML is sent with `Cache-Control: no-cache`, so browsers check for a new version on every visit and don't keep an old `index.html` after a deploy. If your server block has its own `expires` or `Cache-Control` rules, those are used instead
- Folders whose file names contain a content hash can be cached by browsers for a year: put them into `STATIC_CACHE_DIRS`, e.g. `assets` (Vite, VitePress, Docusaurus), `_astro` (Astro), `_nuxt` (Nuxt) or `_next/static` (Next.js export). Only list folders where every file has a hash in its name

<br>

## Without nginx

If you don't want nginx, set `NGINX_STATUS` to `0`. Your app then gets the server port in `PORT` and has to listen on all addresses (`0.0.0.0` or `::`), not only on `localhost`. The console warns you if it doesn't. Static mode needs nginx.

<br>

## Real Visitor IP

nginx passes the visitor IP on to your app (`X-Real-IP`, `X-Forwarded-For`), also when there is a proxy in front of it. It only takes the IP from `X-Forwarded-For` for requests from addresses it trusts:

| In front of nginx | What to set |
|-------------------|-------------|
| Nothing, visitors connect to the server port | Nothing |
| Cloudflare Tunnel (`CLOUDFLARED_STATUS=1`) | Nothing, the tunnel connects from `127.0.0.1`, which is always trusted |
| Another container in a Docker network | Nothing, `172.16.0.0/12` is always trusted |
| Cloudflare proxy (orange cloud) on your server port | `CLOUDFLARE_IPS_STATUS=1`: Cloudflare's IP ranges are fetched on every start |
| Your own reverse proxy | Its IP or range in `NGINX_TRUSTED_IPS`, e.g. `192.168.0.10, 10.0.0.0/8` |

These settings are global, in `nginx/nginx.conf`. Older installs have real IP lines in the server block of `nginx/conf.d/default.conf`; they are removed automatically on startup. Don't add `set_real_ip_from` to your server block: there it replaces all of the global rules, the console warns you about it.

In your app, trust nginx only, like `app.set('trust proxy', 'loopback')` in Express. Without nginx (`NGINX_STATUS=0`) your app gets the connections itself and has to handle proxy headers on its own.

<br>

## Auto-Update System

The egg includes an intelligent auto-update system that keeps your installation current with the latest features and security updates.

### How it works:

- **Automatic Version Checking**: Uses the [GitHub Version API](https://github.com/Ym0T/github-version-api), hosted at `api.tavuru.de`, to check for new releases
- **Smart Differential Updates**: Downloads only changed files, not the entire codebase
- **Selective Updates**: Only updates core system files (modules, nginx configuration, scripts)
- **User Data Protection**: Never touches your `app/` directory or `nginx/conf.d/default.conf`
- **Signed Updates**: Every update package is signed. The updater checks the signature before installing anything and refuses packages that don't match
- **Self-Update Capability**: Can safely update its own update mechanism

### Update Behavior:

#### **Automatic Mode (Default)**
- `AUTOUPDATE_STATUS=1`, `AUTOUPDATE_FORCE=1`
- Automatically downloads and applies updates on startup
- Shows detailed progress during updates
- Creates backups before applying changes

#### **Conservative Mode**
- `AUTOUPDATE_STATUS=1`, `AUTOUPDATE_FORCE=0`
- Checks for updates and shows availability
- Updates must be manually approved

#### **Disabled Mode**
- `AUTOUPDATE_STATUS=0`
- Skips all update operations

### What Gets Updated:

- ✅ **Module scripts** (modules/)
- ✅ **nginx configuration** (nginx/, except `nginx/conf.d/default.conf`)
- ✅ **Core scripts** (start-modules.sh)
- ✅ **Documentation** (README.md, LICENSE)
- ❌ **Your app** (app/, including node_modules and build output)
- ❌ **Your server block** (nginx/conf.d/default.conf; the current template is `default.conf.example`)

<br>

## Git Module

- Put your repository URL into `GIT_REPO`. On installation it is cloned into `app/`
- For private repositories also set `USERNAME` and `ACCESS_TOKEN` (a personal access token), and `GIT_BRANCH` if you don't want the default branch
- Set `GIT_STATUS` to `1` to update `app/` on every start, before the dependencies are installed and the app is built. It follows `GIT_BRANCH` (or the branch that is checked out) and only fast-forwards, it never creates merge commits
- After a force push the update fails and the server starts with the current code. Set `GIT_RESET` to `1` to always match the remote branch exactly: local commits and changes to tracked files in `app/` are discarded, untracked files like `.env`, `node_modules/` and the build output stay
- Reinstalling the server updates `app/` instead of deleting it. The unchanged example app is replaced with your repository. If `app/` contains a different repository or your own files without Git, the installer leaves it untouched and stops with an error
- If the lockfile is out of sync, the dependencies are installed anyway, but the lockfile in `app/` stays as it is in your repository, so `git pull` keeps working (see [modules/node](modules/node/README.md))

<br>

## Cronjob

The egg includes a **container-native cron engine** for scheduled tasks, no system cron required.

- Set `CRON_STATUS` to `1`
- Edit `/home/container/crontab` (created on the first start if it doesn't exist)
- Jobs run in the background next to your application, the output goes to `/home/container/logs/cron.log`

```bash
# Every minute
* * * * * echo "$(date): Task executed" >> /home/container/logs/task.log

# Every night at 3 AM: run a script of your app
0 3 * * * cd /home/container/app && node scripts/cleanup.js >> /home/container/logs/cleanup.log 2>&1

# Every hour: call an endpoint of your app
0 * * * * curl -fsS http://127.0.0.1:3000/cron >> /home/container/logs/cron-endpoint.log 2>&1
```

Each time field is either `*` or a single number without leading zeros. Steps (`*/15`), ranges (`1-5`) and lists (`1,15`) are not supported. Always use absolute paths.

<br>

## SSL Certificate with Certbot

The Certbot module gets a Let's Encrypt certificate through the DNS-01 challenge. No open port 80 is needed. With a Cloudflare Tunnel you don't need this, Cloudflare handles TLS.

1. Set `CERTBOT_STATUS=1`, `CERTBOT_EMAIL` and `CERTBOT_DOMAIN`. Use `CERTBOT_STAGING=1` for the first try
2. Start the server. Certbot shows a TXT record for `_acme-challenge.yourdomain.com`
3. Create that record at your DNS provider and wait a few minutes
4. In the Pterodactyl console type a space and press Enter, twice
5. Once it works with staging, set `CERTBOT_STAGING=0` and `CERTBOT_FORCE_RENEWAL=1` for a real certificate, then set `CERTBOT_FORCE_RENEWAL` back to `0`
6. Copy `nginx/conf.d/default-ssl.conf.example` over `nginx/conf.d/default.conf`
7. Replace `<port>` with your server port and `<domain>` with your domain, then restart
8. Point an `A` record of your domain to the server IP and open `https://yourdomain.com:<port>`

nginx handles HTTPS, your app keeps running on plain http behind it. Plain http requests on the port are redirected to https.

Certificates are valid for 90 days and are **not** renewed automatically. Renew them before they expire with `CERTBOT_FORCE_RENEWAL=1`.

<br>

## 🚀 Cloudflared Tunnel Tutorial

With **Cloudflared**, you can create a secure tunnel to your server, making it accessible over the internet **without** complicated port forwarding!
[Cloudflared | Create a remotely-managed tunnel](https://developers.cloudflare.com/cloudflare-one/connections/connect-networks/get-started/create-remote-tunnel/)

### 📌 Requirements
- A [Cloudflare](https://dash.cloudflare.com/) account

---

- 🔹 **Step 1: Log in to Zero Trust and go to Networks > Tunnel**
- 🔹 **Step 2: Select Create a tunnel.**
- 🔹 **Step 3: Choose Cloudflared for the connector type and select Next.**
- 🔹 **Step 4: Enter a name for your tunnel.**
- 🔹 **Step 5: Select Save tunnel.**
- 🔹 **Step 6: Save the token. (The token is very long)**

---

- 🔹 **Step 7: In Pterodactyl, set `CLOUDFLARED_STATUS` to `1`**
- 🔹 **Step 8: Add your token to `CLOUDFLARED_TOKEN`**
- 🔹 **Step 9: In Cloudflare, add public hostname**
- 🔹 **Step 10: Select http and URL "localhost" + your server port (e.g., `localhost:25565`)**
- 🔹 **Step 11: Restart your server**

Your app is now accessible via your Cloudflare domain! nginx passes the visitor's IP and `https` on to your app.

<br>

## Log Cleaner Module

The LogCleaner module automatically cleans up temporary files and old logs on container startup.

| Variable | Default | Description |
|----------|---------|-------------|
| `LOGCLEANER_STATUS` | `1` | Enable (`1`) or disable (`0`) log cleanup |
| `MAX_SIZE_MB` | `10` | Delete logs larger than this size (MB) |
| `MAX_AGE_DAYS` | `30` | Delete logs older than this many days |

What gets cleaned: everything in `/home/container/tmp/` and `*.log` files in `/home/container/logs/` that exceed the size or age limit.

<br>

## Project Structure

```
/home/container/
├── app/                # Your Node.js app (cloned from GIT_REPO or the example app)
├── modules/
│   ├── autoupdate/     # Auto-update module
│   ├── certbot/        # SSL certificate module
│   ├── cloudflare_ips/ # Cloudflare IP ranges for the real visitor IP
│   ├── cloudflared/    # Cloudflare Tunnel module
│   ├── cron/           # Cron engine
│   ├── git/            # Git pull on startup
│   ├── logcleaner/     # Log cleanup module
│   ├── node/           # Dependency install and build
│   └── nginx/          # Starts nginx and your app
├── nginx/
│   ├── nginx.conf      # Main configuration
│   ├── conf.d/         # Your server block (default.conf) and examples
│   └── snippets/       # Server mode and static mode locations
├── logs/               # nginx and module logs
├── tmp/                # Temporary files, generated nginx includes
├── letsencrypt/        # Certificates (created by the certbot module)
├── .npm/               # npm cache
├── .cache/             # Corepack cache and install state
├── crontab             # Your cron jobs (created by the cron module)
├── start-modules.sh    # Module orchestrator
└── VERSION             # Current version file
```

<br>

## Notes

- Node.js, npm, Corepack, Bun and nginx are part of the image. The versions are shown in the console on every start
- `npm install -g` works without root: global packages go to `/home/container/.npm-global`
- `npx` and Corepack don't ask for confirmation, because the Pterodactyl console would never answer
- Native addons (e.g. `bcrypt`, `sharp`, `better-sqlite3`) can be compiled, the image contains the build tools
- Console input is passed on to your app
- The panel stops the server with `SIGINT`. Your app and nginx get the signal and have 25 seconds to shut down
- Auto-updates are served from `api.tavuru.de`, which runs the [GitHub Version API](https://github.com/Ym0T/github-version-api). Its source code is public, so you can check exactly what it does

<br>

## 💙 Contributors

A **huge thank you** to everyone who contributes to this project – whether through code, bug reports, feature ideas, testing, or helping others in the issues and discussions. 🙏

<a href="https://github.com/Ym0T/pterodactyl-nginx-nodejs-egg/graphs/contributors">
  <img src="https://contrib.rocks/image?repo=Ym0T/pterodactyl-nginx-nodejs-egg" alt="Contributors" />
</a>

### Want to contribute?

Contributions are always welcome! Feel free to open an [issue](https://github.com/Ym0T/pterodactyl-nginx-nodejs-egg/issues) or submit a [pull request](https://github.com/Ym0T/pterodactyl-nginx-nodejs-egg/pulls). ⭐ If this egg is useful to you, consider giving the repo a star!

<br>

## License

[MIT License](https://choosealicense.com/licenses/mit/)

<br>

<div align="center">

Egg by [Ym0T](https://github.com/Ym0T)

</div>

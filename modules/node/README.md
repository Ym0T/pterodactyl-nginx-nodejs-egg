# Node.js Module

Installs the dependencies of your app and builds it on every start, before nginx and the app are started.

## Features

- Detects the package manager: the `packageManager` field in `package.json` first, then the lockfile, otherwise npm
- npm, pnpm and Yarn (through Corepack) and Bun are part of the image
- Installs exactly what the lockfile says (`npm ci`, `pnpm install --frozen-lockfile`, `yarn install --immutable`, `bun install --frozen-lockfile`)
- Skips the install when `package.json`, the lockfile, the package manager settings and the Node.js version haven't changed
- Installs the devDependencies even with `NODE_ENV=production`, because the build usually needs them
- Runs your build command. If the install or the build fails, the previous build stays online (see below)
- Tools of your project (`vite`, `next`, `tsc`, ...) can be called by name in the build and start command

## Configuration

| Env Variable    | Default                | Description |
|-----------------|------------------------|-------------|
| `NODE_INSTALL`  | `1`                    | Install the dependencies on startup |
| `INSTALL_CMD`   | ``                     | Own install command, see below. Empty = detected automatically |
| `BUILD_CMD`     | ``                     | Command that builds the app, e.g. `npm run build`. Empty = no build |
| `NODE_ENV`      | `production`           | Passed to the build and the app (not to the install, see above) |
| `APP_DIR`       | `/home/container/app`  | Folder of your app |

## Package managers

| Detected by | Package manager | Install command |
|-------------|-----------------|-----------------|
| `"packageManager": "pnpm@..."` or `pnpm-lock.yaml` | pnpm | `pnpm install --frozen-lockfile` |
| `"packageManager": "yarn@..."` or `yarn.lock` | Yarn 1 or Yarn 2+ | `yarn install --frozen-lockfile` / `yarn install --immutable` |
| `"packageManager": "bun@..."`, `bun.lock` or `bun.lockb` | Bun | `bun install --frozen-lockfile` |
| `package-lock.json`, `npm-shrinkwrap.json` or nothing | npm | `npm ci` (`npm install` without a lockfile) |

pnpm and Yarn come through Corepack: the version from `packageManager` is downloaded on first use and cached in `/home/container/.cache`.

## Own install command

Set `INSTALL_CMD` if the automatic command doesn't fit your project:

| Example | Use |
|---------|-----|
| `npm ci --ignore-scripts` | Don't run the install scripts of packages |
| `npm ci --legacy-peer-deps` | Install despite conflicting peer dependencies |
| `pnpm install --frozen-lockfile --filter my-app...` | Install only one app of a monorepo |

- It runs in `APP_DIR` instead of the automatic command, without `NODE_ENV` like the automatic one
- There is **no fallback**: if it fails, nothing else is tried, so options such as `--ignore-scripts` are never dropped
- It still needs a `package.json` and `NODE_INSTALL=1`, and runs only when something has changed (including the command itself)
- `--ignore-scripts` also skips packages that need their scripts to work, e.g. some native addons
- With an app from Git, the lockfile is kept as it is in your repository

## When the install or the build fails

The error is shown in the console. Whether the server still starts depends on what is left from before:

- **Static mode**: if `index.html` from an earlier build is still in `STATIC_DIR`, nginx keeps serving that build
- **Server mode**: if a build succeeded before, the app is started with that build. Some build tools clean their output folder before they fail; then the app can't start and the console shows its error
- **No earlier build** (first start, or nothing left of it): the start stops, as there is nothing to serve

The site stays on the previous version until an install and a build succeed again.

## When the lockfile is out of sync

This applies to the automatic install, not to `INSTALL_CMD`. If `package.json` was changed without updating the lockfile, the install from the lockfile fails. The module then retries without the lockfile check (e.g. `npm install`) and prints a warning, so the server still starts.

- **App from Git** (`app/.git` exists): the lockfile in `app/` is put back as it is in your repository after the install, and a lockfile the install created without one in the repository is removed. `app/` stays identical to your repository, so `git pull` keeps working. Fix the lockfile in your repository: run the install on your computer and commit the lockfile
- **Uploaded app** (no Git): the install updates the lockfile in `app/`

## Example Output

```bash
───────────────────────────────────────────────
[Node] Installing dependencies
[Node] Package manager: pnpm (pnpm-lock.yaml)
[Node] Running: pnpm install --frozen-lockfile --config.confirmModulesPurge=false
[Node] Dependencies installed in 14s.
───────────────────────────────────────────────
[Node] Building the app
[Node] Running: pnpm build
[Node] Build finished in 32s.
```

On the next start without changes:

```bash
[Node] Dependencies are up to date (package.json and lockfile unchanged).
[Node] Delete app/node_modules to force a fresh install.
```

## Notes

- Delete `app/node_modules` to force a fresh install
- The build runs on every start. If it takes long and your code rarely changes, you can also build locally, commit the output and leave `BUILD_CMD` empty
- One-off commands such as database migrations fit into the build command too: `npm run build && npx prisma migrate deploy`
- With Yarn Plug'n'Play there is no `node_modules`; start the app with `yarn start` or `yarn node server.js`

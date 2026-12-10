# Pterodactyl Nginx Node.js Egg
FROM debian:trixie-slim

LABEL author="Ym0T" maintainer="ym0t@tuta.com"
LABEL org.opencontainers.image.source="https://github.com/Ym0T/pterodactyl-nginx-nodejs-egg"
LABEL org.opencontainers.image.description="Pterodactyl Egg for Node.js web applications behind nginx, with Git deployment, cron jobs, SSL certificates, Cloudflare Tunnel and signed auto-updates"
LABEL org.opencontainers.image.licenses="MIT"

# Node.js major version of this image (22, 24, 26, ...)
ARG NODE_MAJOR=24
# Set by the workflow. A changed value invalidates the build cache of the RUN below it,
# so the package gets reinstalled when a new version is out. CACHE_MONTH forces a
# monthly rebuild for the Debian packages. NODE_VERSION and BUN_VERSION are declared
# further down, so a new Node.js or Bun release only rebuilds its own layer.
ARG NGINX_VERSION
ARG CLOUDFLARED_VERSION
ARG CACHE_MONTH

ENV DEBIAN_FRONTEND=noninteractive

# System packages, nginx (mainline from nginx.org) and cloudflared
RUN echo "Upstream: nginx=${NGINX_VERSION} cloudflared=${CLOUDFLARED_VERSION} month=${CACHE_MONTH}" \
    && apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates \
        curl \
        wget \
        gnupg \
        git \
        openssl \
        unzip \
        xz-utils \
        procps \
        # Needed by the Node.js 25+ release binaries
        libatomic1 \
        # Init process: passes the stop signal on to nginx and the Node.js app
        tini \
        # node-gyp: native addons that ship no prebuilt binary
        build-essential \
        python3 \
        # SSL certificates (certbot module)
        certbot \
    && curl -fsSL https://nginx.org/keys/nginx_signing.key | gpg --dearmor -o /usr/share/keyrings/nginx-archive-keyring.gpg \
    && echo "deb [signed-by=/usr/share/keyrings/nginx-archive-keyring.gpg] https://nginx.org/packages/mainline/debian trixie nginx" > /etc/apt/sources.list.d/nginx.list \
    && printf "Package: *\nPin: origin nginx.org\nPin: release o=nginx\nPin-Priority: 900\n" > /etc/apt/preferences.d/99nginx \
    && apt-get update \
    && apt-get install -y --no-install-recommends nginx \
    && ARCH=$(dpkg --print-architecture) \
    && case "$ARCH" in amd64|arm64) ;; *) echo "Unsupported architecture: $ARCH" && exit 1 ;; esac \
    && wget -q -O /tmp/cloudflared.deb "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-${ARCH}.deb" \
    && dpkg -i /tmp/cloudflared.deb \
    && rm -f /tmp/cloudflared.deb \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/* /tmp/* /var/tmp/*

# Node.js from the official release tarball, checked against the published SHA-256 sums.
# The workflow passes the newest release of NODE_MAJOR; without it the newest one is looked up here.
ARG NODE_VERSION
RUN set -eu; \
    case "$(dpkg --print-architecture)" in \
        amd64) NODE_ARCH=x64 ;; \
        arm64) NODE_ARCH=arm64 ;; \
    esac; \
    version="${NODE_VERSION:-}"; \
    if [ -z "$version" ]; then \
        version=$(curl -fsSL https://nodejs.org/dist/index.json | grep -o "\"version\":\"v${NODE_MAJOR}\.[0-9.]*\"" | head -n 1 | cut -d'"' -f4); \
    fi; \
    version="${version#v}"; \
    case "$version" in \
        "${NODE_MAJOR}".*) ;; \
        *) echo "Node.js version '${version}' is not a ${NODE_MAJOR}.x release"; exit 1 ;; \
    esac; \
    file="node-v${version}-linux-${NODE_ARCH}.tar.xz"; \
    cd /tmp; \
    curl -fsSLO "https://nodejs.org/dist/v${version}/${file}"; \
    curl -fsSL "https://nodejs.org/dist/v${version}/SHASUMS256.txt" | grep " ${file}\$" | sha256sum -c -; \
    tar -xJf "$file" -C /usr/local --strip-components=1 --no-same-owner; \
    rm -f "$file"; \
    # pnpm and Yarn through Corepack, which Node.js 25+ no longer ships.
    # The version from "packageManager" in package.json is downloaded on first use.
    npm install -g corepack@latest; \
    corepack enable; \
    npm cache clean --force; \
    rm -rf /tmp/* /root/.npm; \
    echo "Node.js $(node --version), npm $(npm --version), Corepack $(corepack --version)"

# Bun from the official release, checked against the published SHA-256 sums.
# x64 uses the baseline build, which also runs on CPUs without AVX2.
ARG BUN_VERSION
RUN set -eu; \
    case "$(dpkg --print-architecture)" in \
        amd64) BUN_ARCH=x64-baseline ;; \
        arm64) BUN_ARCH=aarch64 ;; \
    esac; \
    if [ -n "${BUN_VERSION:-}" ]; then \
        url="https://github.com/oven-sh/bun/releases/download/${BUN_VERSION}"; \
    else \
        url="https://github.com/oven-sh/bun/releases/latest/download"; \
    fi; \
    cd /tmp; \
    curl -fsSLO "${url}/bun-linux-${BUN_ARCH}.zip"; \
    curl -fsSL "${url}/SHASUMS256.txt" | grep " bun-linux-${BUN_ARCH}.zip\$" | sha256sum -c -; \
    unzip -q "bun-linux-${BUN_ARCH}.zip"; \
    install -m 0755 "bun-linux-${BUN_ARCH}/bun" /usr/local/bin/bun; \
    ln -sf bun /usr/local/bin/bunx; \
    rm -rf /tmp/*; \
    echo "Bun $(bun --version)"

# Create user and set environment variables
RUN useradd -m -d /home/container -s /bin/bash container \
    && echo "USER=container" >> /etc/environment \
    && echo "HOME=/home/container" >> /etc/environment

# The server runs without root, so global npm packages, caches and Bun's global
# packages go to the writable home directory. Pterodactyl attaches a TTY: without
# these settings npx and Corepack would stop and wait for a "y" in the console.
ENV USER=container \
    HOME=/home/container \
    NPM_CONFIG_PREFIX=/home/container/.npm-global \
    NPM_CONFIG_YES=true \
    NPM_CONFIG_UPDATE_NOTIFIER=false \
    NPM_CONFIG_FUND=false \
    COREPACK_ENABLE_DOWNLOAD_PROMPT=0 \
    PATH=/home/container/.npm-global/bin:/home/container/.bun/bin:${PATH}

WORKDIR /home/container

STOPSIGNAL SIGINT

# Copy entrypoint script
COPY ./entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

# tini -g sends the stop signal to the whole process group, so nginx, npm and
# the Node.js app all get it, not just the shell that started them
ENTRYPOINT ["/usr/bin/tini", "-g", "--"]
CMD ["/entrypoint.sh"]

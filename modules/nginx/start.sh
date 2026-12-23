#!/usr/bin/env bash
set -euo pipefail
trap 'echo -e "${RED}[Startup] Error on line $LINENO${NC}"' ERR

# Color definitions
RED='\033[0;31m'
BLUE='\033[0;34m'; BOLD_BLUE='\033[1;34m'
WHITE='\033[0;37m'; GREEN='\033[0;32m'
YELLOW='\033[0;33m'; CYAN='\033[1;36m'
NC='\033[0m'

# Header function
header() {
  echo -e "${BLUE}───────────────────────────────────────────────${NC}"
  echo -e "${BOLD_BLUE}$1${NC}"
}

# Helper to test enabled status: true or 1
enabled() { [[ "$1" =~ ^(true|1)$ ]]; }

fail() {
  echo -e "${RED}[Startup] ERROR: $1${NC}"
  exit 1
}

valid_port() { [[ "$1" =~ ^[0-9]{1,5}$ ]] && (( 10#$1 >= 1 && 10#$1 <= 65535 )); }

# Configuration via environment variables
APP_DIR="${APP_DIR:-/home/container/app}"
APP_MODE="${APP_MODE:-server}"
APP_MODE="${APP_MODE,,}"
NGINX_STATUS="${NGINX_STATUS:-true}"
STARTUP_CMD="${STARTUP_CMD:-npm start}"
NODE_PORT="${NODE_PORT:-3000}"
STATIC_DIR="${STATIC_DIR:-dist}"
STATIC_FALLBACK="${STATIC_FALLBACK:-spa}"
STATIC_FALLBACK="${STATIC_FALLBACK,,}"
STATIC_CACHE_DIRS="${STATIC_CACHE_DIRS:-}"
HTML_CACHE_NOTE=""
SERVER_PORT="${SERVER_PORT:-}"
APP_START_TIMEOUT="${APP_START_TIMEOUT:-60}"
STOP_TIMEOUT="${STOP_TIMEOUT:-25}"
NGINX_CONF="${NGINX_CONF:-/home/container/nginx/nginx.conf}"
NGINX_PREFIX="${NGINX_PREFIX:-/home/container}"
NGINX_TRUSTED_IPS="${NGINX_TRUSTED_IPS:-}"

# Files included by nginx.conf and the server blocks in nginx/conf.d/ (regenerated on every start)
MODE_CONF="${NGINX_PREFIX}/tmp/node-mode.conf"
UPSTREAM_CONF="${NGINX_PREFIX}/tmp/node-upstream.conf"
SNIPPETS_DIR="${NGINX_PREFIX}/nginx/snippets"

# ============================================================================
# CHECK THE CONFIGURATION
# ============================================================================

case "$APP_MODE" in
  server|static) ;;
  *) fail "APP_MODE must be 'server' or 'static', not '${APP_MODE}'." ;;
esac

if enabled "$NGINX_STATUS"; then
  USE_NGINX=true
elif [[ "$APP_MODE" == "static" ]]; then
  fail "APP_MODE=static needs nginx to serve the files. Set NGINX_STATUS to 1."
else
  USE_NGINX=false
fi

APP_PORT=""
if [[ "$APP_MODE" == "server" ]]; then
  if $USE_NGINX; then
    valid_port "$NODE_PORT" || fail "NODE_PORT '${NODE_PORT}' is not a valid port."
    [[ "$NODE_PORT" != "$SERVER_PORT" ]] \
      || fail "NODE_PORT (${NODE_PORT}) must differ from the server port: nginx listens on ${SERVER_PORT}."
    APP_PORT="$NODE_PORT"
  else
    valid_port "$SERVER_PORT" || fail "SERVER_PORT is not set, so the app doesn't know which port to use."
    APP_PORT="$SERVER_PORT"
  fi
  [[ -d "$APP_DIR" ]] \
    || fail "${APP_DIR} does not exist. Set GIT_REPO and reinstall the server, or upload your app into app/."
fi

STATIC_ROOT=""
if [[ "$APP_MODE" == "static" ]]; then
  # The path ends up in the nginx configuration, so only allow plain path characters
  [[ "$STATIC_DIR" =~ ^[A-Za-z0-9._/-]+$ && "$STATIC_DIR" != *..* ]] \
    || fail "STATIC_DIR '${STATIC_DIR}' may only contain letters, digits, '.', '_', '-' and '/', and no '..'."
  if [[ "$STATIC_DIR" == /* ]]; then
    STATIC_ROOT="${STATIC_DIR%/}"
  else
    STATIC_ROOT="${APP_DIR}/${STATIC_DIR%/}"
  fi
  if [[ ! -f "${STATIC_ROOT}/index.html" ]]; then
    echo -e "${YELLOW}[Startup] WARNING: ${STATIC_ROOT}/index.html not found.${NC}"
    echo -e "${YELLOW}[Startup] Check STATIC_DIR and that BUILD_CMD builds into that folder.${NC}"
  fi

  case "$STATIC_FALLBACK" in
    spa|404) ;;
    *) fail "STATIC_FALLBACK must be 'spa' or '404', not '${STATIC_FALLBACK}'." ;;
  esac

  # Folders whose files may be cached for a year (comma or space separated).
  # read -a splits without expanding wildcards.
  CACHE_DIRS=()
  read -r -a cache_entries <<< "${STATIC_CACHE_DIRS//[,$'\r']/ }"
  for dir in "${cache_entries[@]}"; do
    dir="${dir#/}"
    dir="${dir%/}"
    [[ -n "$dir" ]] || continue
    [[ "$dir" =~ ^[A-Za-z0-9._/-]+$ && "$dir" != *..* ]] \
      || fail "STATIC_CACHE_DIRS: '${dir}' may only contain letters, digits, '.', '_', '-' and '/', and no '..'."
    [[ " ${CACHE_DIRS[*]} " == *" ${dir} "* ]] || CACHE_DIRS+=("$dir")
  done
fi

# ============================================================================
# NGINX CONFIGURATION
# ============================================================================

# Write the upstream of the Node.js app. The backup address is used when the
# app doesn't answer on the first one.
# Usage: write_upstream <address> <backup address>
write_upstream() {
  cat > "$UPSTREAM_CONF" <<EOF
# Generated on every start by modules/nginx/start.sh from NODE_PORT. Do not edit.
upstream node_app {
    server ${1}:${APP_PORT} max_fails=0;
    server ${2}:${APP_PORT} max_fails=0 backup;
    keepalive 16;
}
EOF
}

# Real visitor IPs: nginx/nginx.conf trusts localhost and the Docker networks in the http block,
# nginx/conf.d/cloudflare_real_ip.conf (Cloudflare IPs module) and trusted_real_ip.conf add more.
# set_real_ip_from in a server block replaces all of them for that server block.
CONF_DIR="${NGINX_PREFIX}/nginx/conf.d"
TRUSTED_REAL_IP_CONF="${CONF_DIR}/trusted_real_ip.conf"

# The auto-updater keeps nginx/conf.d/default.conf, so older installs still have the stock
# real_ip lines in their server block. Remove them so the global settings apply.
migrate_legacy_real_ip() {
  local conf base
  for conf in "$CONF_DIR"/*.conf; do
    [[ -f "$conf" ]] || continue
    base=$(basename "$conf")
    case "$base" in
      trusted_real_ip.conf) continue ;;
      cloudflare_real_ip.conf)
        if grep -qE '^[[:space:]]*(real_ip_header|real_ip_recursive)[[:space:]]+' "$conf"; then
          sed -i -E \
            -e '/^[[:space:]]*real_ip_header[[:space:]]+/d' \
            -e '/^[[:space:]]*real_ip_recursive[[:space:]]+/d' \
            "$conf"
          echo -e "${WHITE}[Startup] Removed legacy real_ip_header/real_ip_recursive from nginx/conf.d/${base}${NC}"
        fi
        continue
        ;;
    esac
    if grep -qE '^[[:space:]]*set_real_ip_from[[:space:]]+172\.18\.0\.0/16;' "$conf" \
      && grep -qE '^[[:space:]]*real_ip_header[[:space:]]+CF-Connecting-IP;' "$conf"; then
      sed -i -E \
        -e 's|^([[:space:]]*)set_real_ip_from[[:space:]]+127\.0\.0\.1;[[:space:]]*$|\1# Real IP settings are configured globally in nginx/nginx.conf (and nginx/conf.d/cloudflare_real_ip.conf when enabled)|' \
        -e '/^[[:space:]]*set_real_ip_from[[:space:]]+172\.18\.0\.0\/16;[[:space:]]*$/d' \
        -e '/^[[:space:]]*real_ip_header[[:space:]]+CF-Connecting-IP;[[:space:]]*$/d' \
        -e '/^[[:space:]]*real_ip_recursive[[:space:]]+on;[[:space:]]*$/d' \
        "$conf"
      echo -e "${WHITE}[Startup] Removed the old real_ip lines from nginx/conf.d/${base}, the global settings in nginx/nginx.conf apply now${NC}"
    fi
    if grep -qE '^[[:space:]]*set_real_ip_from[[:space:]]+' "$conf"; then
      echo -e "${YELLOW}[Startup] WARNING: nginx/conf.d/${base} has its own set_real_ip_from rules. For its server block they replace the global ones (Docker networks, Cloudflare IPs, NGINX_TRUSTED_IPS).${NC}"
    fi
  done
}

# NGINX_TRUSTED_IPS: your own proxies in front of nginx (IPs or CIDR ranges, comma or space separated)
write_trusted_ips() {
  local entries=() ip count=0
  # read -a splits without expanding wildcards
  read -r -a entries <<< "${NGINX_TRUSTED_IPS//[,$'\r']/ }"
  {
    echo "# Generated on every start by modules/nginx/start.sh from NGINX_TRUSTED_IPS. Do not edit."
    for ip in "${entries[@]}"; do
      if [[ "$ip" =~ ^[0-9a-fA-F.:]+(/[0-9]{1,3})?$ ]]; then
        echo "set_real_ip_from ${ip};"
        count=$((count + 1))
      else
        echo -e "${YELLOW}[Startup] WARNING: NGINX_TRUSTED_IPS: '${ip}' is not an IP address or CIDR range, ignored.${NC}" >&2
      fi
    done
  } > "$TRUSTED_REAL_IP_CONF"
  (( count == 0 )) || echo -e "${WHITE}[Startup] Trusted proxies from NGINX_TRUSTED_IPS: ${count}${NC}"
}

if $USE_NGINX; then
  mkdir -p "${NGINX_PREFIX}/tmp" "${NGINX_PREFIX}/logs" "$CONF_DIR"
  migrate_legacy_real_ip
  write_trusted_ips

  if [[ "$APP_MODE" == "server" ]]; then
    snippet="${SNIPPETS_DIR}/node-server.conf"
    [[ -f "$snippet" ]] || fail "${snippet} not found. Reinstall the server to restore it."
    write_upstream 127.0.0.1 "[::1]"
    cp "$snippet" "$MODE_CONF"
  else
    snippet="${SNIPPETS_DIR}/node-static.conf"
    [[ -f "$snippet" ]] || fail "${snippet} not found. Reinstall the server to restore it."
    echo "# Generated on every start by modules/nginx/start.sh. Static mode, no upstream." > "$UPSTREAM_CONF"
    sed -e "s|__STATIC_ROOT__|${STATIC_ROOT}|g" \
      -e "s|__STATIC_FALLBACK__|@static_${STATIC_FALLBACK}|g" "$snippet" > "$MODE_CONF"
    # HTML gets "no-cache" through the $static_expires map in nginx/nginx.conf. Left out if
    # that map is missing (an own or older nginx.conf, e.g. restored from an update backup),
    # or if nginx/conf.d has own expires or Cache-Control rules: those win, and an own
    # "expires" in the server block doesn't clash with ours.
    if ! grep -qsE '^[^#]*map[[:space:]].*\$static_expires' "$NGINX_CONF"; then
      sed -i '/^expires \$static_expires;/d' "$MODE_CONF"
      HTML_CACHE_NOTE="nginx.conf has no \$static_expires map (own or older nginx.conf?), HTML caching is left unchanged"
    elif grep -qsiE '^[^#]*(expires|cache-control)' "${NGINX_PREFIX}/nginx/conf.d/"*.conf; then
      sed -i '/^expires \$static_expires;/d' "$MODE_CONF"
      HTML_CACHE_NOTE="Own expires/Cache-Control rules found, HTML caching is left to them"
    fi
    for dir in "${CACHE_DIRS[@]}"; do
      cat >> "$MODE_CONF" <<EOF

# STATIC_CACHE_DIRS: the files in /${dir}/ have a content hash in their name, so browsers may keep them for a year
location /${dir}/ {
    try_files \$uri =404;
    expires 1y;
}
EOF
    done
  fi

  test_ok=true
  test_output=$(nginx -t -q -c "$NGINX_CONF" -p "$NGINX_PREFIX" -e /dev/stderr 2>&1) || test_ok=false
  # An own "expires" in a file outside nginx/conf.d clashes with ours in the server block:
  # drop ours, the own rule wins
  if ! $test_ok && [[ "$test_output" == *'"expires" directive is duplicate'* ]] \
    && grep -q '^expires \$static_expires;' "$MODE_CONF" 2>/dev/null; then
    sed -i '/^expires \$static_expires;/d' "$MODE_CONF"
    HTML_CACHE_NOTE="Own expires/Cache-Control rules found, HTML caching is left to them"
    test_ok=true
    test_output=$(nginx -t -q -c "$NGINX_CONF" -p "$NGINX_PREFIX" -e /dev/stderr 2>&1) || test_ok=false
  fi
  if ! $test_ok; then
    echo "$test_output"
    fail "The nginx configuration is invalid, see above."
  fi
  [[ -z "$test_output" ]] || echo "$test_output"
fi

# ============================================================================
# START THE SERVICES
# ============================================================================

NGINX_PID=""
APP_PID=""
PIDS=()
STOPPING=false

# True if at least one of the given processes is still running
alive() {
  local pid
  for pid in "$@"; do
    if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
      return 0
    fi
  done
  return 1
}

# True if all of the given processes are still running
all_alive() {
  local pid
  for pid in "$@"; do
    alive "$pid" || return 1
  done
  return 0
}

# Wait up to <seconds> for the given processes to exit
# Usage: wait_for_exit <seconds> <pid>...
wait_for_exit() {
  local deadline=$((SECONDS + $1))
  shift
  while alive "$@" && (( SECONDS < deadline )); do
    sleep 0.2
  done
  ! alive "$@"
}

# Stop the given processes: SIGTERM, then SIGKILL if they don't exit in time
# Usage: terminate <pid>...
terminate() {
  alive "$@" || return 0
  kill -TERM "$@" 2>/dev/null || true
  if ! wait_for_exit 10 "$@"; then
    echo -e "${YELLOW}[Startup] Still running after 10s, killing it.${NC}"
    kill -KILL "$@" 2>/dev/null || true
  fi
  wait "$@" 2>/dev/null || true
}

# The panel stops the server with SIGINT. tini (see Dockerfile) passes it on to
# every process, so nginx and the app shut down by themselves; give them time.
on_stop_signal() {
  local signal="$1"
  $STOPPING && return 0
  STOPPING=true
  echo -e "\n${YELLOW}[Startup] Received SIG${signal}, stopping the server...${NC}"
  # Without tini nobody else forwards the signal
  if [[ "$(cat /proc/1/comm 2>/dev/null)" != "tini" ]] && (( ${#PIDS[@]} )); then
    kill -s "$signal" "${PIDS[@]}" 2>/dev/null || true
  fi
  if (( ${#PIDS[@]} )) && ! wait_for_exit "$STOP_TIMEOUT" "${PIDS[@]}"; then
    echo -e "${YELLOW}[Startup] Not stopped after ${STOP_TIMEOUT}s, sending SIGTERM.${NC}"
    terminate "${PIDS[@]}"
  fi
  echo -e "${GREEN}[Startup] Server stopped.${NC}"
  exit 0
}
trap 'on_stop_signal INT' INT
trap 'on_stop_signal TERM' TERM

# True if something accepts connections on <address>:<port>
port_open_on() { (exec 3<>"/dev/tcp/$1/$2") 2>/dev/null; }
port_open() { port_open_on 127.0.0.1 "$1" || port_open_on ::1 "$1"; }

# True if the port is only bound to 127.0.0.1 and/or ::1, so it can't be reached
# from outside the container
loopback_only() {
  local addresses
  addresses=$(awk -v port=":$(printf '%04X' "$1")" \
    '$4 == "0A" && substr($2, length($2) - 4) == port {print $2}' /proc/net/tcp /proc/net/tcp6 2>/dev/null) || true
  [[ -n "$addresses" ]] || return 1
  ! grep -qvE '^(0100007F|00000000000000000000000001000000):' <<< "$addresses"
}

# Wait until the app listens on its port
# Returns: 0 listening, 1 timeout, 2 the app or nginx exited
wait_for_app() {
  local deadline=$((SECONDS + APP_START_TIMEOUT)) next_note=$((SECONDS + 10))
  while (( SECONDS < deadline )); do
    all_alive "${PIDS[@]}" || return 2
    port_open "$APP_PORT" && return 0
    if (( SECONDS >= next_note )); then
      echo -e "${WHITE}[Startup] Waiting for the app to listen on port ${APP_PORT}...${NC}"
      next_note=$((SECONDS + 10))
    fi
    sleep 0.5
  done
  return 1
}

start_nginx() {
  echo -e "${WHITE}[Startup] Starting nginx $(nginx -v 2>&1 | awk -F/ '{print $2}') on port ${SERVER_PORT:-?}${NC}"
  nginx -c "$NGINX_CONF" -p "$NGINX_PREFIX" -e /dev/stderr &
  NGINX_PID=$!
  PIDS+=("$NGINX_PID")
}

header "[Startup] Starting services"

if [[ "$APP_MODE" == "server" ]]; then
  echo -e "${WHITE}[Startup] Starting the Node.js app: ${STARTUP_CMD}${NC}"
  if $USE_NGINX; then
    echo -e "${WHITE}[Startup] The app gets port ${APP_PORT} (PORT), nginx forwards the requests from port ${SERVER_PORT:-?} to it${NC}"
  else
    echo -e "${WHITE}[Startup] nginx disabled: the app listens on the server port itself (PORT=${APP_PORT})${NC}"
  fi
  # The app reads its port from PORT. SERVER_PORT is set to the same value, so
  # apps written for other Pterodactyl Node.js eggs don't collide with nginx.
  # Background jobs start with SIGINT ignored and stdin from /dev/null: env
  # restores the default signal handling and <&0 passes the console input on.
  # Docker sets HOSTNAME to the container's host name, which resolves to the container
  # IP. The Next.js standalone server listens on HOSTNAME, where nginx can't reach it.
  (
    cd "$APP_DIR"
    export PORT="$APP_PORT" SERVER_PORT="$APP_PORT" HOSTNAME=0.0.0.0
    export PATH="${APP_DIR}/node_modules/.bin:${PATH}"
    exec env --default-signal=INT,QUIT bash -c "$STARTUP_CMD"
  ) <&0 &
  APP_PID=$!
  PIDS+=("$APP_PID")

  # nginx starts once the app is ready, so it connects to the address the app
  # actually listens on. "|| ready=$?" keeps the ERR trap from reporting a timeout.
  ready=0
  wait_for_app || ready=$?
  case "$ready" in
    0)
      echo -e "${GREEN}[Startup] The app is listening on port ${APP_PORT}.${NC}"
      # An app that listens on "localhost" may only be reachable on ::1
      if $USE_NGINX && ! port_open_on 127.0.0.1 "$APP_PORT" && port_open_on ::1 "$APP_PORT"; then
        echo -e "${WHITE}[Startup] The app only listens on ::1 (IPv6 localhost), nginx connects there.${NC}"
        write_upstream "[::1]" 127.0.0.1
      fi
      if ! $USE_NGINX && loopback_only "$APP_PORT"; then
        echo -e "${YELLOW}[Startup] WARNING: The app only listens on localhost, so it can't be reached from outside.${NC}"
        echo -e "${YELLOW}[Startup] Without nginx it has to listen on all addresses (0.0.0.0 or ::), e.g. app.listen(process.env.PORT).${NC}"
      fi
      ;;
    1)
      echo -e "${YELLOW}[Startup] WARNING: The app does not listen on port ${APP_PORT} after ${APP_START_TIMEOUT}s.${NC}"
      echo -e "${YELLOW}[Startup] Make sure it listens on process.env.PORT.${NC}"
      if $USE_NGINX; then
        echo -e "${YELLOW}[Startup] Until it does, nginx answers with 502 Bad Gateway.${NC}"
      fi
      ;;
  esac

  if $USE_NGINX && (( ready != 2 )); then
    start_nginx
    sleep 0.5
  fi
else
  start_nginx
  echo -e "${WHITE}[Startup] Static mode: serving ${STATIC_ROOT}${NC}"
  if [[ "$STATIC_FALLBACK" == "404" ]]; then
    echo -e "${WHITE}[Startup] Unknown paths: 404.html with status 404 (STATIC_FALLBACK=404)${NC}"
  else
    echo -e "${WHITE}[Startup] Unknown paths: index.html for client-side routing (STATIC_FALLBACK=spa)${NC}"
  fi
  (( ${#CACHE_DIRS[@]} == 0 )) \
    || echo -e "${WHITE}[Startup] Cached for a year: ${CACHE_DIRS[*]/#//}${NC}"
  [[ -z "$HTML_CACHE_NOTE" ]] || echo -e "${WHITE}[Startup] ${HTML_CACHE_NOTE}${NC}"
  sleep 1
fi

if all_alive "${PIDS[@]}"; then
  # Success message (the panel marks the server as running when it sees it)
  echo -e "${GREEN}[Startup] Services successfully launched!${NC}"

  # Copyright footer
  echo -e " "
  echo -e "\033[0;34m───────────────────────────────────────────────\033[0m"
  echo -e "\033[1;36m© 2026 by Ym0T - Thanks to all contributors\033[0m"
  echo -e "\033[1;36mScript: \033[4;34mhttps://github.com/Ym0T\033[0m"
  echo -e "\033[1;36mLicensed under the MIT License.\033[0m"
  echo -e "\033[1;36mSee the LICENSE file for details.\033[0m"
  echo -e "\033[0;34m───────────────────────────────────────────────\033[0m"
fi

# ============================================================================
# KEEP RUNNING UNTIL ONE OF THE SERVICES EXITS
# ============================================================================

exited=""
for pid in "${PIDS[@]}"; do
  if ! alive "$pid"; then
    exited="$pid"
    break
  fi
done

# "|| rc=$?" keeps the ERR trap quiet, the exit code is reported below
rc=0
if [[ -n "$exited" ]]; then
  wait "$exited" || rc=$?
else
  wait -n -p exited "${PIDS[@]}" || rc=$?
fi
# wait -p leaves the variable unset if it returned without a process
exited="${exited:-}"

# A stop signal is handled by on_stop_signal, which exits on its own
STOPPING=true
if [[ "$exited" == "$APP_PID" ]]; then
  name="The Node.js app"
  others=("$NGINX_PID")
else
  name="nginx"
  others=("$APP_PID")
fi

if (( rc == 0 )); then
  echo -e "${YELLOW}[Startup] ${name} exited.${NC}"
else
  echo -e "${RED}[Startup] ${name} exited with code ${rc}, see the output above.${NC}"
  if [[ "$exited" == "$APP_PID" ]]; then
    echo -e "${RED}[Startup] Check the start command (STARTUP_CMD), the dependencies (NODE_INSTALL) and the build (BUILD_CMD).${NC}"
  fi
fi

if [[ -n "${others[0]}" ]] && alive "${others[@]}"; then
  echo -e "${WHITE}[Startup] Stopping the remaining services...${NC}"
  terminate "${others[@]}"
fi
exit "$rc"

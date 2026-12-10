#!/usr/bin/env bash
# Ensure Unix line endings
sed -i 's/\r$//' "$0"
find modules -type f -name "*.sh" -exec sed -i 's/\r$//' {} + 2>/dev/null || true

set -euo pipefail
trap 'echo -e "${RED}[Orchestrator] Error on line $LINENO${NC}"' ERR

# Enable nullglob so non-matching globs expand to empty
shopt -s nullglob

# Color definitions
BLUE='\033[0;34m'; BOLD_BLUE='\033[1;34m'
WHITE='\033[0;37m'; GREEN='\033[0;32m'
YELLOW='\033[0;33m'; RED='\033[0;31m'
NC='\033[0m'

# header function for consistent separators
header() {
  echo -e " "
  echo -e "\n${BLUE}───────────────────────────────────────────────${NC}"
  echo -e "${BOLD_BLUE}[Orchestrator] $1${NC}"
}

# Start orchestration
echo -e "\n${BOLD_BLUE}[Orchestrator] Module orchestration starting...${NC}"

# Helper to test enabled status: true or 1
is_enabled() { [[ "$1" =~ ^(true|1)$ ]]; }

# Show the versions shipped with the image
header "Image versions"
show_version() { echo -e "${WHITE}  $(printf '%-12s' "$1") ${2:-${3:-not found}}${NC}"; }
show_version "Debian"      "$(cat /etc/debian_version 2>/dev/null)"
show_version "Node.js"     "$(node --version 2>/dev/null | sed 's/^v//')"
show_version "npm"         "$(npm --version 2>/dev/null)"
show_version "Corepack"    "$(corepack --version 2>/dev/null)" "not found (pnpm and Yarn unavailable)"
show_version "Bun"         "$(bun --version 2>/dev/null)"
show_version "nginx"       "$(nginx -v 2>&1 | awk -F/ '/^nginx version/ {print $2}')"
show_version "cloudflared" "$(cloudflared --version 2>/dev/null | awk 'NR==1 {print $3}')"
show_version "Git"         "$(git --version 2>/dev/null | awk '{print $3}')"
show_version "Certbot"     "$(dpkg-query -W -f='${Version}' certbot 2>/dev/null | cut -d- -f1)"

# 1) Run logcleaner first if enabled
LOGCLEANER_STATUS="${LOGCLEANER_STATUS:-false}"
if is_enabled "$LOGCLEANER_STATUS"; then
  header "Running module: logcleaner"
  modules/logcleaner/start.sh
fi

# 2) Run auto-update if enabled (only if module exists)
AUTOUPDATE_STATUS="${AUTOUPDATE_STATUS:-true}"
if is_enabled "$AUTOUPDATE_STATUS" && [[ -f "modules/autoupdate/start.sh" ]]; then
  header "Running module: autoupdate"
  modules/autoupdate/start.sh
fi

# 3) Run git before the other modules so they and the app use the freshly pulled code
GIT_STATUS="${GIT_STATUS:-false}"
if is_enabled "$GIT_STATUS" && [[ -x "modules/git/start.sh" ]]; then
  header "Running module: git"
  modules/git/start.sh
fi

# 4) Execute other modules (except the ones with a fixed position)
for module_dir in modules/*/; do
  module_name=$(basename "$module_dir")
  [[ "$module_name" =~ ^(autoupdate|logcleaner|git|node|nginx)$ ]] && continue
  start_script="${module_dir}start.sh"
  status_var="${module_name^^}_STATUS"
  status="${!status_var:-false}"

  # Skip silently if disabled
  if ! is_enabled "$status"; then
    continue
  fi

  # Run module if script is executable
  if [[ -x "$start_script" ]]; then
    header "Running module: ${module_name}"
    "$start_script"
  fi
done

# 5) Install the dependencies and build the app (decides on its own what to do)
header "Running module: node"
modules/node/start.sh

# 6) Start nginx and the Node.js app last (blocking until the server stops)
header "Running module: nginx"
exec modules/nginx/start.sh

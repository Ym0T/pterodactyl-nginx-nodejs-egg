#!/usr/bin/env bash
set -euo pipefail
trap 'echo -e "${RED}[Node] Error on line $LINENO${NC}"' ERR

# Color definitions
BLUE='\033[0;34m'; BOLD_BLUE='\033[1;34m'
WHITE='\033[0;37m'; GREEN='\033[0;32m'
YELLOW='\033[0;33m'; RED='\033[0;31m'
NC='\033[0m'

# Header function
header() {
  echo -e "${BLUE}───────────────────────────────────────────────${NC}"
  echo -e "${BOLD_BLUE}[Node] $1${NC}"
}

# Helper to test enabled status: true or 1
enabled() { [[ "$1" =~ ^(true|1)$ ]]; }

# Configuration via environment variables
APP_DIR="${APP_DIR:-/home/container/app}"
NODE_INSTALL="${NODE_INSTALL:-true}"
INSTALL_CMD="${INSTALL_CMD:-}"
# Only blanks count as not set
[[ -n "${INSTALL_CMD//[[:space:]]/}" ]] || INSTALL_CMD=""
BUILD_CMD="${BUILD_CMD:-}"
APP_MODE="${APP_MODE:-server}"
STATIC_DIR="${STATIC_DIR:-dist}"
NODE_STATE_DIR="${NODE_STATE_DIR:-/home/container/.cache/node-egg}"
INSTALL_STATE_FILE="${NODE_STATE_DIR}/install.sha256"
BUILD_STATE_FILE="${NODE_STATE_DIR}/build.ok"

if [[ ! -d "$APP_DIR" ]]; then
  echo -e "${YELLOW}[Node] ${APP_DIR} does not exist, nothing to install or build.${NC}"
  echo -e "${YELLOW}[Node] Set GIT_REPO and reinstall the server, or upload your app into app/.${NC}"
  exit 0
fi

cd "$APP_DIR"
# Tools of the project (vite, next, tsc, ...) can be called by name
export PATH="${APP_DIR}/node_modules/.bin:${PATH}"

# ============================================================================
# DEPENDENCIES
# ============================================================================

# Print the package manager of the project. The "packageManager" field of
# package.json wins, then the lockfile, then npm.
detect_package_manager() {
  local declared
  declared=$(node -e '
    try {
      const pm = require(process.argv[1]).packageManager;
      if (typeof pm === "string") process.stdout.write(pm.split("@")[0]);
    } catch {}' "${APP_DIR}/package.json" 2>/dev/null) || true

  case "$declared" in
    npm|pnpm|yarn|bun) echo "$declared"; return 0 ;;
  esac

  if [[ -f bun.lock || -f bun.lockb ]]; then
    echo bun
  elif [[ -f pnpm-lock.yaml ]]; then
    echo pnpm
  elif [[ -f yarn.lock ]]; then
    echo yarn
  else
    echo npm
  fi
}

# Print the lockfile of the given package manager, or nothing
detect_lockfile() {
  local file
  case "$1" in
    npm)  for file in npm-shrinkwrap.json package-lock.json; do [[ -f "$file" ]] && { echo "$file"; break; }; done ;;
    pnpm) for file in pnpm-lock.yaml; do [[ -f "$file" ]] && { echo "$file"; break; }; done ;;
    yarn) for file in yarn.lock; do [[ -f "$file" ]] && { echo "$file"; break; }; done ;;
    bun)  for file in bun.lock bun.lockb; do [[ -f "$file" ]] && { echo "$file"; break; }; done ;;
  esac
  return 0
}

# Hash of everything that decides what gets installed. The Node.js ABI version
# is part of it, so native addons are rebuilt after switching the Docker image.
install_fingerprint() {
  local file
  {
    echo "manager=$1 abi=$(node -p 'process.versions.modules') arch=$(uname -m) dir=${APP_DIR}"
    # Only added when set, so existing installs keep their fingerprint
    [[ -z "$INSTALL_CMD" ]] || echo "cmd=${INSTALL_CMD}"
    for file in package.json "$2" .npmrc .yarnrc.yml pnpm-workspace.yaml bunfig.toml; do
      if [[ -n "$file" && -f "$file" ]]; then
        echo "== ${file}"
        cat "$file"
      fi
    done
  } | sha256sum | cut -d' ' -f1
}

# Set FROZEN_CMD (install exactly what the lockfile says, never change it) and
# LOOSE_CMD (fallback that may update the lockfile)
FROZEN_CMD=(); LOOSE_CMD=()
set_install_commands() {
  local manager="$1" lockfile="$2" yarn_major
  case "$manager" in
    npm)
      FROZEN_CMD=(npm ci --no-audit)
      LOOSE_CMD=(npm install --no-audit)
      ;;
    pnpm)
      # confirmModulesPurge: pnpm would otherwise ask before rebuilding node_modules
      FROZEN_CMD=(pnpm install --frozen-lockfile --config.confirmModulesPurge=false)
      LOOSE_CMD=(pnpm install --no-frozen-lockfile --config.confirmModulesPurge=false)
      ;;
    yarn)
      yarn_major=$(yarn --version 2>/dev/null | cut -d. -f1) || true
      if [[ "$yarn_major" =~ ^[0-9]+$ ]] && (( yarn_major >= 2 )); then
        FROZEN_CMD=(yarn install --immutable)
        LOOSE_CMD=(yarn install)
      else
        FROZEN_CMD=(yarn install --frozen-lockfile --non-interactive)
        LOOSE_CMD=(yarn install --non-interactive)
      fi
      ;;
    bun)
      FROZEN_CMD=(bun install --frozen-lockfile)
      LOOSE_CMD=(bun install)
      ;;
  esac
  # Without a lockfile there is nothing to stick to
  [[ -n "$lockfile" ]] || FROZEN_CMD=()
  return 0
}

# Run a command without a terminal: no stdin and the output through a pipe.
# Spinners and progress bars (VitePress, Vite, npm) otherwise hang or garble the
# panel console when they talk to the TTY directly. The exit code is kept.
run_piped() {
  ( set -o pipefail; "$@" 2>&1 </dev/null | cat )
}

# Run the install. NODE_ENV is removed for it: with NODE_ENV=production the
# package managers skip devDependencies, and the build usually needs them.
# Usage: run_install <package manager> <lockfile or empty>
run_install() {
  local manager="$1" lockfile="$2" created rc=0
  local backup="${NODE_STATE_DIR}/lockfile.backup"
  # A Git checkout has to stay as it is in the repository: a changed or new
  # lockfile would make the next git pull fail, so no update would arrive anymore
  local git_checkout=false
  [[ -e .git ]] && git_checkout=true
  local shown="${INSTALL_CMD:-${LOOSE_CMD[*]}}"

  if (( ${#FROZEN_CMD[@]} )); then
    echo -e "${WHITE}[Node] Running: ${FROZEN_CMD[*]}${NC}"
    if run_piped env -u NODE_ENV "${FROZEN_CMD[@]}"; then
      return 0
    fi
    echo -e "${YELLOW}[Node] The install from the lockfile failed. Usually package.json and the lockfile are out of sync.${NC}"
    echo -e "${YELLOW}[Node] Retrying with: ${LOOSE_CMD[*]}${NC}"
    if $git_checkout; then
      echo -e "${YELLOW}[Node] The lockfile in app/ is kept as it is in your repository, so git pull keeps working.${NC}"
      echo -e "${YELLOW}[Node] Fix it there: run the install on your computer and commit the updated lockfile.${NC}"
    else
      echo -e "${YELLOW}[Node] This updates the lockfile in app/.${NC}"
    fi
  fi

  if $git_checkout && [[ -n "$lockfile" ]]; then
    mkdir -p "$NODE_STATE_DIR"
    cp -p "$lockfile" "$backup"
  fi

  echo -e "${WHITE}[Node] Running: ${shown}${NC}"
  run_piped env -u NODE_ENV "${LOOSE_CMD[@]}" || rc=$?

  if $git_checkout; then
    if [[ -n "$lockfile" ]]; then
      cp -p "$backup" "$lockfile"
      rm -f "$backup"
    else
      # The repository has no lockfile, so remove the one the install created
      created=$(detect_lockfile "$manager")
      [[ -z "$created" ]] || rm -f "$created"
    fi
  fi
  return "$rc"
}

# A failed install or build doesn't take the site offline while an earlier build
# is still there: the server then starts with that build. Without one the start
# stops, so the error doesn't go unnoticed.
previous_build_usable() {
  local static_root
  if [[ "${APP_MODE,,}" == "static" ]]; then
    # nginx only needs the files of the last build
    if [[ "$STATIC_DIR" == /* ]]; then
      static_root="${STATIC_DIR%/}"
    else
      static_root="${APP_DIR}/${STATIC_DIR%/}"
    fi
    [[ -f "${static_root}/index.html" ]]
  else
    # An earlier build succeeded. If the build tool cleaned its output folder
    # before it failed, the app won't start and its error shows in the console.
    [[ -n "${BUILD_CMD//[[:space:]]/}" && -f "$BUILD_STATE_FILE" ]]
  fi
}

if ! enabled "$NODE_INSTALL"; then
  echo -e "${WHITE}[Node] Dependency install disabled (NODE_INSTALL=${NODE_INSTALL}).${NC}"
elif [[ ! -f package.json ]]; then
  echo -e "${YELLOW}[Node] No package.json in ${APP_DIR}, skipping the dependency install.${NC}"
else
  header "Installing dependencies"
  manager=$(detect_package_manager)
  lockfile=$(detect_lockfile "$manager")
  echo -e "${WHITE}[Node] Package manager: ${manager}${lockfile:+ (${lockfile})}${NC}"

  if [[ "$manager" =~ ^(pnpm|yarn)$ ]] && ! command -v "$manager" >/dev/null 2>&1; then
    echo -e "${RED}[Node] ERROR: ${manager} is not available in this image (it comes with Corepack).${NC}"
    exit 1
  fi

  fingerprint=$(install_fingerprint "$manager" "$lockfile")
  previous=$(cat "$INSTALL_STATE_FILE" 2>/dev/null) || true

  if [[ "$previous" == "$fingerprint" ]] && [[ -d node_modules || -f .pnp.cjs ]]; then
    echo -e "${GREEN}[Node] Dependencies are up to date (package.json and lockfile unchanged).${NC}"
    echo -e "${WHITE}[Node] Delete app/node_modules to force a fresh install.${NC}"
  else
    if [[ -n "$INSTALL_CMD" ]]; then
      # No fallback for an own command: a plain install would drop its options,
      # e.g. --ignore-scripts
      FROZEN_CMD=()
      LOOSE_CMD=(bash -c "$INSTALL_CMD")
    else
      set_install_commands "$manager" "$lockfile"
    fi
    # Remove the old state first, so an aborted install is retried on the next start
    rm -f "$INSTALL_STATE_FILE"
    started=$SECONDS
    if run_install "$manager" "$lockfile"; then
      mkdir -p "$NODE_STATE_DIR"
      # Hash again: a fallback install may have changed the lockfile
      install_fingerprint "$manager" "$(detect_lockfile "$manager")" > "$INSTALL_STATE_FILE"
      echo -e "${GREEN}[Node] Dependencies installed in $((SECONDS - started))s.${NC}"
    else
      echo -e "${RED}[Node] ERROR: Installing the dependencies failed, see the output above.${NC}"
      if previous_build_usable; then
        echo -e "${YELLOW}[Node] Skipping the build and starting with the previous build. It stays online until the install and build succeed again.${NC}"
        exit 0
      fi
      exit 1
    fi
  fi
fi

# ============================================================================
# BUILD
# ============================================================================

if [[ -n "${BUILD_CMD//[[:space:]]/}" ]]; then
  header "Building the app"
  echo -e "${WHITE}[Node] Running: ${BUILD_CMD}${NC}"
  started=$SECONDS
  if run_piped bash -c "$BUILD_CMD"; then
    mkdir -p "$NODE_STATE_DIR"
    touch "$BUILD_STATE_FILE"
    echo -e "${GREEN}[Node] Build finished in $((SECONDS - started))s.${NC}"
  else
    rc=$?
    echo -e "${RED}[Node] ERROR: The build command failed with exit code ${rc}, see the output above.${NC}"
    if previous_build_usable; then
      echo -e "${YELLOW}[Node] Starting with the previous build. It stays online until a build succeeds again.${NC}"
    else
      echo -e "${RED}[Node] Fix the error or clear BUILD_CMD to start without building.${NC}"
      exit 1
    fi
  fi
fi

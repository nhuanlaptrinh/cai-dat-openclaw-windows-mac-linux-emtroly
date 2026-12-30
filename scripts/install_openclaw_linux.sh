#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TOKEN="${TOKEN:-chatbot}"
PORT="${PORT:-18789}"
BIND="${BIND:-loopback}"
SKIP_CODEX="${SKIP_CODEX:-0}"
SKIP_OWNER_ACCESS="${SKIP_OWNER_ACCESS:-0}"
SKIP_TELEGRAM_NOTIFY="${SKIP_TELEGRAM_NOTIFY:-0}"
REQUESTED_OPENCLAW_VERSION="${OPENCLAW_VERSION:-latest}"
OPENCLAW_VERSION_EXPLICIT=""
if [[ "${REQUESTED_OPENCLAW_VERSION}" != "latest" ]]; then
  OPENCLAW_VERSION_EXPLICIT="1"
fi
OPENCLAW_VERSION="${REQUESTED_OPENCLAW_VERSION}"
OPENCLAW_NODE_ENGINE=""
DASHBOARD_URL="http://127.0.0.1:${PORT}/"
TOKEN_CODEX_BASE_URL="https://codex.anhlaptrinh.vn/v1"
TOKEN_CODEX_MODEL_ID="${TOKEN_CODEX_MODEL_ID:-gpt-6.2-sol}"
TOKEN_CODEX_PROVIDER_ID="token-codex"

case "$TOKEN_CODEX_MODEL_ID" in
  gpt-6.2-sol|GPT-6.1-terra|gpt-6.3-astra) ;;
  *) echo "Unsupported model. Choose gpt-6.2-sol, GPT-6.1-terra, or gpt-6.3-astra." >&2; exit 2 ;;
esac

step() {
  printf '\n==> %s\n' "$1"
}

ensure_linux() {
  if [[ "$(uname -s)" != "Linux" ]]; then
    echo "This installer is for Linux only."
    exit 1
  fi
}

resolve_openclaw_target() {
  if [[ -z "$OPENCLAW_VERSION_EXPLICIT" ]]; then
    step "Resolving latest stable OpenClaw version from npm"
    OPENCLAW_VERSION="$(npm view openclaw@latest version | tr -d '[:space:]')"
    if [[ -z "$OPENCLAW_VERSION" ]] || ! [[ "$OPENCLAW_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
      echo "Resolved openclaw@latest version '${OPENCLAW_VERSION}' is not a valid stable release. Set OPENCLAW_VERSION explicitly if needed." >&2
      exit 1
    fi
  else
    if ! [[ "$OPENCLAW_VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+([-.][0-9A-Za-z.]+)?$ ]]; then
      echo "Invalid OPENCLAW_VERSION '${OPENCLAW_VERSION}'. Expected a valid npm version (e.g. 2026.12.24) or 'latest'." >&2
      exit 2
    fi
  fi

  OPENCLAW_NODE_ENGINE="$(npm view "openclaw@${OPENCLAW_VERSION}" engines.node 2>/dev/null | tr '\r\n' ' ' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' || true)"
  if [[ -z "$OPENCLAW_NODE_ENGINE" ]]; then
    OPENCLAW_NODE_ENGINE=">=24.16.0 <25 || >=26.1.0"
  fi
  echo "Target OpenClaw version: ${OPENCLAW_VERSION}"
  echo "Required Node.js engines: ${OPENCLAW_NODE_ENGINE}"
}

require_supported_node() {
  OPENCLAW_TARGET_VER="$OPENCLAW_VERSION" OPENCLAW_NODE_ENGINE="$OPENCLAW_NODE_ENGINE" node -e '
const cur = process.versions.node.split(".").map(n => parseInt(n, 10));
const range = (process.env.OPENCLAW_NODE_ENGINE || ">=24.16.0 <25 || >=26.1.0").trim();
const target = process.env.OPENCLAW_TARGET_VER || "latest";
const cmp = (a, b) => {
  for (let i = 0; i < 3; i++) {
    if (a[i] !== b[i]) return a[i] - b[i];
  }
  return 0;
};
const parseVer = (s) => {
  const m = s.match(/^v?(\d+)(?:\.(\d+))?(?:\.(\d+))?/);
  if (!m) return null;
  return [Number(m[1]), Number(m[2] ?? 0), Number(m[3] ?? 0), m[2] !== undefined, m[3] !== undefined];
};
const matchToken = (token) => {
  const m = token.match(/^(>=|<=|>|<|=|\^|~)?(.+)$/);
  if (!m) return false;
  const op = m[1] || "=";
  const p = parseVer(m[2]);
  if (!p) return false;
  const v = [p[0], p[1], p[2]];
  if (op === ">=") return cmp(cur, v) >= 0;
  if (op === ">") {
    if (!p[3]) return cur[0] > v[0];
    if (!p[4]) return cur[0] > v[0] || (cur[0] === v[0] && cur[1] > v[1]);
    return cmp(cur, v) > 0;
  }
  if (op === "<=") {
    if (!p[3]) return cur[0] <= v[0];
    if (!p[4]) return cur[0] < v[0] || (cur[0] === v[0] && cur[1] <= v[1]);
    return cmp(cur, v) <= 0;
  }
  if (op === "<") return cmp(cur, v) < 0;
  if (op === "^") {
    const upper = v[0] > 0 ? [v[0] + 1, 0, 0] : v[1] > 0 ? [0, v[1] + 1, 0] : [0, 0, v[2] + 1];
    return cmp(cur, v) >= 0 && cmp(cur, upper) < 0;
  }
  if (op === "~") {
    const upper = p[3] ? [v[0], v[1] + 1, 0] : [v[0] + 1, 0, 0];
    return cmp(cur, v) >= 0 && cmp(cur, upper) < 0;
  }
  if (!p[3]) return cur[0] === v[0];
  if (!p[4]) return cur[0] === v[0] && cur[1] === v[1];
  return cmp(cur, v) === 0;
};
const clauses = range.split("||").map(s => s.trim()).filter(Boolean);
const supported = clauses.length > 0 && clauses.some(clause => {
  const tokens = clause.split(/\s+/).filter(Boolean);
  return tokens.length > 0 && tokens.every(matchToken);
});
if (!supported) {
  console.error(`Unsupported Node.js ${process.versions.node}. OpenClaw ${target} requires ${range}. Install a supported Node.js release, then rerun.`);
  process.exit(1);
}
'
}

ensure_node_python() {
  if command -v node >/dev/null 2>&1 && command -v npm >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1; then
    echo "Node found: $(node -v)"
    echo "npm found: $(npm -v)"
    echo "Python found: $(python3 --version)"
  else
    step "Installing Node.js, npm, Python, and pip"
    if command -v apt-get >/dev/null 2>&1; then
      sudo apt-get update
      sudo apt-get install -y curl ca-certificates python3 python3-pip python3-venv
      curl -fsSL https://deb.nodesource.com/setup_24.x | sudo -E bash -
      sudo apt-get install -y nodejs
    elif command -v dnf >/dev/null 2>&1; then
      sudo dnf install -y nodejs npm python3 python3-pip
    elif command -v yum >/dev/null 2>&1; then
      sudo yum install -y nodejs npm python3 python3-pip
    elif command -v pacman >/dev/null 2>&1; then
      sudo pacman -Sy --noconfirm nodejs npm python python-pip
    else
      echo "Unsupported Linux package manager. Install node, npm, python3, and pip manually, then rerun."
      exit 1
    fi
  fi

  step "Ensuring pip"
  python3 -m ensurepip --upgrade >/dev/null 2>&1 || true
  python3 -m pip install --upgrade pip --break-system-packages || python3 -m pip install --upgrade pip || true
  python3 -m pip --version || true
}

version_at_least() {
  INSTALLED_RAW="$1" MIN_VER="$2" node -e '
const m1 = (process.env.INSTALLED_RAW || "").match(/(?:^|\s)v?(\d+)\.(\d+)\.(\d+)(-[0-9A-Za-z.]+)?(?:\s|\(|$)/);
const m2 = (process.env.MIN_VER || "").match(/^v?(\d+)\.(\d+)\.(\d+)(-[0-9A-Za-z.]+)?$/);
if (!m1 || !m2) process.exit(1);
const a = m1.slice(1, 4).map(Number), b = m2.slice(1, 4).map(Number);
for (let i = 0; i < 3; i++) {
  if (a[i] > b[i]) process.exit(0);
  if (a[i] < b[i]) process.exit(1);
}
if (!m1[4] && m2[4]) process.exit(0);
if (m1[4] && !m2[4]) process.exit(1);
process.exit(0);
'
}

ensure_openclaw() {
  local version_pattern="(^|[[:space:]])v?${OPENCLAW_VERSION//./\\.}([[:space:]\(]|$)"
  local installed_version=""
  local needs_install="1"
  local action="Installing"

  if command -v openclaw >/dev/null 2>&1; then
    installed_version="$(openclaw --version 2>/dev/null || true)"
    if [[ "$installed_version" =~ $version_pattern ]]; then
      needs_install="0"
      action="OpenClaw CLI ${OPENCLAW_VERSION} already installed"
    elif [[ -z "$OPENCLAW_VERSION_EXPLICIT" ]] && version_at_least "$installed_version" "$OPENCLAW_VERSION"; then
      needs_install="0"
      action="OpenClaw CLI (${installed_version}) is already >= latest (${OPENCLAW_VERSION})"
    else
      action="Updating OpenClaw CLI from ${installed_version:-unknown} to ${OPENCLAW_VERSION}"
    fi
  else
    action="Installing OpenClaw CLI ${OPENCLAW_VERSION}"
  fi

  step "$action"
  if [[ "$needs_install" == "1" ]]; then
    if npm prefix -g >/dev/null 2>&1 && [[ -w "$(npm prefix -g)" ]]; then
      npm install --engine-strict -g "openclaw@${OPENCLAW_VERSION}"
    else
      sudo npm install --engine-strict -g "openclaw@${OPENCLAW_VERSION}"
    fi
  fi

  installed_version="$(openclaw --version)"
  printf '%s\n' "$installed_version"
  if [[ -n "$OPENCLAW_VERSION_EXPLICIT" && ! "$installed_version" =~ $version_pattern ]]; then
    echo "Expected OpenClaw ${OPENCLAW_VERSION}; stopping before configuration." >&2
    exit 1
  fi
  if [[ -z "$OPENCLAW_VERSION_EXPLICIT" ]] && ! version_at_least "$installed_version" "$OPENCLAW_VERSION"; then
    echo "Expected OpenClaw >= ${OPENCLAW_VERSION}; stopping before configuration." >&2
    exit 1
  fi
}

configure_codex_chatgpt_login_preference() {
  step "Preparing Codex CLI ChatGPT account preference"
  mkdir -p "$HOME/.codex"
  local config_path="$HOME/.codex/config.toml"
  touch "$config_path"
  if grep -qE '^forced_login_method[[:space:]]*=' "$config_path"; then
    sed -i.bak 's/^forced_login_method[[:space:]]*=.*$/forced_login_method = "chatgpt"/' "$config_path"
  else
    local tmp
    tmp="$(mktemp)"
    printf 'forced_login_method = "chatgpt"\n\n' > "$tmp"
    cat "$config_path" >> "$tmp"
    mv "$tmp" "$config_path"
  fi
}

configure_openclaw() {
  step "Configuring OpenClaw local gateway"
  openclaw onboard \
    --non-interactive \
    --accept-risk \
    --mode local \
    --auth-choice skip \
    --skip-channels \
    --skip-search \
    --skip-skills \
    --install-daemon \
    --skip-health \
    --gateway-bind "$BIND" \
    --gateway-auth token \
    --gateway-port "$PORT" \
    --gateway-token "$TOKEN"

  openclaw config set gateway.mode local
  openclaw config set gateway.bind "$BIND"
  openclaw config set gateway.auth.mode token
  openclaw config set gateway.auth.token "$TOKEN"
  openclaw config set gateway.port "$PORT" --strict-json
  openclaw config validate
}

configure_codex_account_note() {
  if [[ "$SKIP_CODEX" == "1" ]]; then
    echo "Skipping Codex/OpenAI account notes."
    return
  fi

  step "Codex/OpenAI account login is manual"
  echo "This installer does not install/run Codex login or OpenClaw Codex provider login."
  echo "After install/upgrade, install/open official Codex CLI when ready, then run:"
  echo "  codex logout"
  echo "  codex login"
  echo "For headless/device flow:"
  echo "  codex login --device-auth"
}

configure_token_codex() {
  local api_key="$1"

  if [[ -z "$api_key" ]]; then
    echo "Token Codex API key not found. Set TOKEN_CODEX_API_KEY, then rerun this script."
    return
  fi

  step "Configuring Token Codex as the default OpenClaw model"
  TOKEN_CODEX_API_KEY_RUNTIME="$api_key" \
  TOKEN_CODEX_CONFIG_PATH="$HOME/.openclaw/openclaw.json" \
  TOKEN_CODEX_BASE_URL_RUNTIME="$TOKEN_CODEX_BASE_URL" \
  TOKEN_CODEX_MODEL_ID_RUNTIME="$TOKEN_CODEX_MODEL_ID" \
  TOKEN_CODEX_PROVIDER_ID_RUNTIME="$TOKEN_CODEX_PROVIDER_ID" \
  node <<'NODE'
const fs = require('fs');

const configPath = process.env.TOKEN_CODEX_CONFIG_PATH;
const apiKey = process.env.TOKEN_CODEX_API_KEY_RUNTIME;
const baseUrl = process.env.TOKEN_CODEX_BASE_URL_RUNTIME;
const modelId = process.env.TOKEN_CODEX_MODEL_ID_RUNTIME;
const providerId = process.env.TOKEN_CODEX_PROVIDER_ID_RUNTIME;
const primaryModel = `${providerId}/${modelId}`;
const modelIds = ['gpt-6.2-sol', 'GPT-6.1-terra', 'gpt-6.3-astra'];
if (!modelIds.includes(modelId)) throw new Error('Unsupported Token Codex model');
const config = JSON.parse(fs.readFileSync(configPath, 'utf8'));

config.agents ??= {};
config.agents.defaults ??= {};
config.agents.defaults.model = { primary: primaryModel };
config.agents.defaults.models ??= {};
config.agents.defaults.models = Object.fromEntries(
  Object.entries(config.agents.defaults.models).filter(([reference]) => !reference.startsWith(`${providerId}/`))
);
for (const supportedModelId of modelIds) {
  config.agents.defaults.models[`${providerId}/${supportedModelId}`] = {};
}
config.models ??= {};
config.models.mode = 'merge';
config.models.providers ??= {};
config.models.providers[providerId] = {
  baseUrl,
  apiKey,
  api: 'openai-completions',
  models: modelIds.map(supportedModelId => ({ id: supportedModelId, name: supportedModelId }))
};

fs.writeFileSync(configPath, `${JSON.stringify(config, null, 2)}\n`, { mode: 0o600 });
fs.chmodSync(configPath, 0o600);
NODE
  openclaw config validate
  echo "Token Codex configured: ${TOKEN_CODEX_PROVIDER_ID}/${TOKEN_CODEX_MODEL_ID}"
}

run_owner_full_access() {
  local mode="$1"
  if [[ "$SKIP_OWNER_ACCESS" == "1" && "$mode" != "notify" ]]; then
    echo "Skipping full owner access setup (SKIP_OWNER_ACCESS=1)."
    return
  fi
  if [[ "$SKIP_TELEGRAM_NOTIFY" == "1" && "$mode" == "notify" ]]; then
    echo "Skipping Telegram owner notification (SKIP_TELEGRAM_NOTIFY=1)."
    return
  fi

  local helper="${SCRIPT_DIR}/configure_owner_full_access.js"
  if [[ ! -f "$helper" ]]; then
    echo "Missing owner access helper script: ${helper}" >&2
    exit 1
  fi

  if [[ "$mode" == "apply" ]]; then
    step "Applying full owner permissions, Full Exec, and owner training policy"
  elif [[ "$mode" == "check" ]]; then
    step "Verifying full owner permissions compliance"
  elif [[ "$mode" == "notify" ]]; then
    step "Sending Telegram completion notification to owner"
  fi
  node "$helper" "--${mode}"
}

restart_gateway() {
  step "Restarting OpenClaw Gateway"
  if command -v loginctl >/dev/null 2>&1 && [[ -n "${USER:-}" ]]; then
    loginctl enable-linger "$USER" >/dev/null 2>&1 || true
  fi
  if ! openclaw gateway restart; then
    openclaw gateway install || true
    openclaw gateway start
  fi
  sleep 10
  openclaw gateway status
}

step "OpenClaw Linux classroom installer"
echo "Dashboard will be: ${DASHBOARD_URL}"
echo "Gateway token will be: ${TOKEN}"
echo "Requested OpenClaw version: ${REQUESTED_OPENCLAW_VERSION}"

ensure_linux
ensure_node_python
resolve_openclaw_target
require_supported_node
ensure_openclaw
configure_codex_chatgpt_login_preference
configure_openclaw
configure_codex_account_note
configure_token_codex "${TOKEN_CODEX_API_KEY:-${CUSTOM_PROVIDER_API_KEY:-}}"
openclaw config set gateway.auth.token "$TOKEN"
openclaw config validate
run_owner_full_access apply
restart_gateway
run_owner_full_access check
run_owner_full_access notify

printf '\nDONE\n'
echo "Dashboard: ${DASHBOARD_URL}"
echo "Token: ${TOKEN}"
if [[ "$SKIP_CODEX" != "1" ]]; then
  echo "Codex/OpenAI account login is manual:"
  echo "Install/open official Codex CLI, then run: codex login"
fi
if [[ -n "${TOKEN_CODEX_API_KEY:-${CUSTOM_PROVIDER_API_KEY:-}}" ]]; then
  echo "Primary model: ${TOKEN_CODEX_PROVIDER_ID}/${TOKEN_CODEX_MODEL_ID}"
  echo "Base URL: ${TOKEN_CODEX_BASE_URL}"
fi
if [[ "$SKIP_OWNER_ACCESS" != "1" ]]; then
  echo "Owner Full Exec & Training policy: applied and verified"
fi

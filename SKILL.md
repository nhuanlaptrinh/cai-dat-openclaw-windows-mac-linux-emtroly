---
name: cai-dat-openclaw-windows-mac-linux-emtroly
description: "Cài đặt hoặc nâng cấp OpenClaw lên phiên bản stable cao nhất hiện nay trên Windows, macOS và Linux với Python/pip, gateway local chạy ngầm, Token Codex (mặc định gpt-6.2-sol; chỉ chọn gpt-6.2-sol, GPT-6.1-terra, gpt-6.3-astra; không tự bật DeepSeek hay tự cài/login Codex CLI) và tự động tích hợp cấp Full Quyền Owner Telegram/Zalo (Full Exec, exact owner layers, duyệt Skill Workshop, owner training AGENTS.md)."
---

# Cai Dat OpenClaw Windows, macOS, Linux

## Chính sách model — 2026-10-29

- Với Token Codex, dùng đúng ba ID API hội thoại/suy luận: `gpt-6.2-sol`, `GPT-6.1-terra`, `gpt-6.3-astra`. Mặc định khi cài mới hoặc không chỉ định model là `gpt-6.2-sol`.
- Primary, fallback và lựa chọn trong wizard chỉ lấy từ danh sách này; không tự dùng alias/model cũ hoặc bật DeepSeek dù môi trường có key. Giữ provider hiện có và ghép `<provider>/<model-id>` đúng case.
- Trước khi apply, xác minh model đích trong `/v1/models` của provider thực tế; nếu không có thì dừng, không tự đổi tên hay chọn model ngoài danh sách. Chỉ cấu hình hiểu ảnh khi đã kiểm tra backend hỗ trợ.
- Đây là chính sách chọn model, không phải quyền tự đổi runtime đang chạy. Không đổi model STT/TTS/tạo ảnh thành model chat; các tính năng media chuyên dụng giữ workflow và kiểm tra riêng.

## Defaults

- Dashboard URL must always be `http://127.0.0.1:18789/`.
- OpenClaw CLI must default to the **highest stable release currently published on npm** (`latest` dist-tag, resolved dynamically via `npm view openclaw@latest version` before installing — `2026.12.24` as of 2026-12-30; configurable via `OPENCLAW_VERSION` or `-OpenClawVersion` to pin a specific version).
- Always resolve `openclaw@latest` to an exact stable version (no pre-release `-beta`/`-alpha`/`-rc` unless explicitly pinned), verify its Node.js requirement via `npm view "openclaw@$OPENCLAW_VERSION" engines.node`, and confirm `openclaw --version` reaches the target version before configuring Gateway.
- Node.js must satisfy the resolved version's `engines.node` from npm (for `2026.12.24`: `>=24.16.0 <25 || >=26.1.0`). Prefer Node.js `24.x` LTS (or `26.x` compatible); do not accept an older installed Node merely because `node` and `npm` exist.
- If OpenClaw is absent or older than the resolved latest stable release, install/upgrade to that latest stable release; if it is already at or above the resolved latest stable release and the user did not explicitly pin a different `OPENCLAW_VERSION`, keep it without downgrading.
- Gateway port must default to `18789`.
- Gateway bind must default to `loopback` so only the local computer can connect.
- Gateway auth mode must default to `token`.
- Gateway token must default to `chatbot` unless the user explicitly requests another value.
- Install or repair Python/pip by default because classroom machines often do not have pip.
- When setting an API-backed model in OpenClaw, always default to provider ID `token-codex`, Base URL `https://codex.anhlaptrinh.vn/v1`, exact case-sensitive model ID `gpt-6.2-sol`, and primary model `token-codex/gpt-6.2-sol`.
- The user may supply the API key through `TOKEN_CODEX_API_KEY`; also accept `CUSTOM_PROVIDER_API_KEY` as a compatibility fallback. Never invent a key, print it, or put a real key in the skill repository.
- If neither API-key variable exists, leave Token Codex unconfigured and clearly tell the user what variable to set before rerunning. Do not replace the missing key with a placeholder inside the live OpenClaw config.
- Although a user may write `GPT-6.2-sol`, normalize the live configuration to `gpt-6.2-sol` because the API model ID is case-sensitive.
- Prepare Codex/OpenAI for ChatGPT/Codex account login, not OpenAI API key, unless the user explicitly asks for API billing.
- Do not install or run Codex login automatically. The teacher/student must install official Codex CLI and run login manually after OpenClaw install.
- Force Codex CLI to prefer ChatGPT account login by setting `forced_login_method = "chatgpt"` in `~/.codex/config.toml`.
- If the OpenClaw Codex plugin/provider is used later, clear `OPENAI_API_KEY` from the spawned Codex app-server environment so a machine-level API key does not skip account login.
- Never print API keys or store them inside the skill files.

## Workflow

1. Detect the operating system first.
2. Resolve and install the latest stable OpenClaw release on npm (`OPENCLAW_VERSION=latest` by default; override via `OPENCLAW_VERSION` / `-OpenClawVersion` only if a specific version is requested).
3. On Windows, prefer `scripts/install_openclaw_windows.ps1`.
4. On macOS/MacBook, prefer `scripts/install_openclaw_macos.sh`.
5. On Linux, prefer `scripts/install_openclaw_linux.sh`.
6. If installing on a different machine, copy or reference the skill folder and run the matching script from that machine.
7. If `TOKEN_CODEX_API_KEY` or `CUSTOM_PROVIDER_API_KEY` is present, configure Token Codex and make `token-codex/gpt-6.2-sol` the OpenClaw primary model.
8. By default, immediately run the bundled full-owner access step (`scripts/configure_owner_full_access.js --apply` before Gateway restart, then `--check` after restart) to configure Full Exec on `main`, optional Telegram bot account (`TELEGRAM_BOT_TOKEN`), exact verified Telegram/Zalo owner permissions (`TELEGRAM_OWNER_ID` / `ZALO_OWNER_ID`), Skill Workshop explicit-review mode, and the verified-owner training block in workspace `AGENTS.md`.
9. After Gateway restart and `--check` pass, automatically send a clean completion notification via Telegram (`scripts/configure_owner_full_access.js --notify`) to the verified Telegram owner ID(s) when a Telegram bot token and owner ID are configured (never including API keys, bot tokens, or secrets in the message; skip with `-SkipTelegramNotify` / `SKIP_TELEGRAM_NOTIFY=1`).
10. After install/upgrade, tell the user to install/log in separately with official Codex CLI only when they also want ChatGPT/Codex account auth outside the Token Codex provider.

## Cấp Full Quyền Owner Telegram + Zalo (mặc định đi kèm khi cài đặt)

Quy trình của skill `cap-full-quyen-owner-telegram-zalo-openclaw` đã được gộp trực tiếp vào skill này qua `scripts/configure_owner_full_access.js` và mặc định chạy tự động trong cả 3 bộ cài Windows/macOS/Linux (trừ khi truyền `-SkipOwnerAccess` / `SKIP_OWNER_ACCESS=1`).

### Phạm vi quyền cuối

- **Agent canonical (`main`) Full Exec**: `tools.profile=full`, `tools.exec={host:"gateway", mode:"full", strictInlineEval:false}`, `tools.fs.workspaceOnly=false`, `tools.elevated.enabled=true`, và đồng bộ native exec approvals (`openclaw approvals set --stdin --json` với `security=full`, `ask=off`, `askFallback=full`, `autoAllowSkills=true`).
- **Telegram & Zalo Personal exact owner**: chỉ nhận ID số đã được chủ sở hữu xác minh (`TELEGRAM_OWNER_ID` / `TELEGRAM_OWNER_IDS`, `ZALO_OWNER_ID` / `ZALO_OWNER_IDS`), tuyệt đối không dùng wildcard owner/elevated/approver và không suy diễn ID từ username/display name:
  - Channel & account `allowFrom` (và đồng bộ các group allowlist sẵn có nếu không phải `*`; không tự mở group mới hay tắt `requireMention` trừ khi truyền rõ `--open-zalo-groups` / `OPEN_ZALO_GROUPS=1`).
  - `commands.ownerAllowFrom` (`telegram:<id>`, `zalouser:<id>`).
  - `tools.elevated.allowFrom.{telegram,zalouser}`.
  - `channels.telegram.execApprovals` & account `execApprovals` (`target: "dm"`, `approvers`), cùng `approvals.exec.targets` và `approvals.plugin.targets` (chế độ `targets`).
  - `agents.{entries.main|list[main]}.tools.toolsBySender`: cấp full (`{}`) cho exact `channel:telegram:<id>` / `channel:zalouser:<id>` và giữ nguyên `deny` cho wildcard `*` (chặn `group:runtime`, `group:fs`, `group:memory`, `group:ui`, `group:automation`, `group:messaging`, `group:nodes`, `group:agents`, `group:plugins`, `sessions_*`, `subagents`, `skill_workshop`).
  - Khi có `TELEGRAM_BOT_TOKEN` (chỉ đọc từ biến môi trường, không in ra log/CLI), tự bật `plugins.entries.telegram.enabled=true`, tạo/cập nhật tài khoản Telegram `dmPolicy=allowlist` và một account-level binding về `main`.
- **Skill Workshop duyệt từng proposal**: giữ quyền duyệt tường minh của owner (không tự động áp dụng `auto`): đặt `plugins.entries["skill-workshop"].config.autonomous.mode="propose"` trên OpenClaw `2026.12+` (hoặc `skills.workshop.approvalPolicy="pending"` trên bản cũ).
- **Verified owner training**: tự động đồng bộ khối quản lý `<!-- sync-openclaw-owner-training:start --> ... <!-- sync-openclaw-owner-training:end -->` vào `<workspace>/AGENTS.md` để owner đã xác minh được dạy bot qua DM/group hợp lệ; chỉ lưu summary an toàn, từ chối lưu mật khẩu/API key/token/cookie/OTP/raw transcript.
- **An toàn giao dịch**: trước khi ghi luôn validate candidate bằng `openclaw config validate --json` trên file tạm, tạo backup riêng (`openclaw.json.before`, `AGENTS.md.before`, `exec-approvals.before.json`, `SHA256SUMS`) dưới `~/.openclaw/backups/owner-full-access-<timestamp>`, và chạy lại `--check` sau khi restart Gateway.

### Chạy riêng bước kiểm tra / cấp quyền (dry-run / apply / check)

```bash
# Dry-run kiểm tra trước khi apply
TELEGRAM_OWNER_ID="<TELEGRAM_OWNER_ID>" node scripts/configure_owner_full_access.js --dry-run

# Apply độc lập (kèm bot token hoặc Zalo ID nếu cần)
TELEGRAM_BOT_TOKEN="<YOUR_TELEGRAM_BOT_TOKEN>" TELEGRAM_OWNER_ID="<TELEGRAM_OWNER_ID>" ZALO_OWNER_ID="<ZALO_OWNER_ID>" \
  node scripts/configure_owner_full_access.js --apply

# Kiểm tra tuân thủ sau khi restart Gateway
TELEGRAM_OWNER_ID="<TELEGRAM_OWNER_ID>" node scripts/configure_owner_full_access.js --check

# Gửi tin nhắn Telegram thông báo hoàn tất tới owner (mặc định tự chạy cuối bộ cài)
TELEGRAM_OWNER_ID="<TELEGRAM_OWNER_ID>" node scripts/configure_owner_full_access.js --notify
```

## Cài mới hoặc nâng cấp OpenClaw

- Trước khi cài, phân giải phiên bản stable cao nhất trên npm bằng `npm view openclaw@latest version` (hoặc dùng bản cụ thể nếu người dùng truyền `OPENCLAW_VERSION` / `-OpenClawVersion`) và kiểm tra yêu cầu Node bằng `npm view "openclaw@${OPENCLAW_VERSION}" engines.node`.
- Nếu lệnh `openclaw` đã có trong `PATH`, đọc phiên bản hiện tại trước: nếu chưa đạt phiên bản stable cao nhất (hoặc người dùng yêu cầu bản cụ thể khác), cập nhật bằng `npm install --engine-strict -g "openclaw@${OPENCLAW_VERSION}"`; nếu đã đạt hoặc cao hơn bản đích khi dùng `latest` thì giữ nguyên không hạ bản.
- Nếu chưa có lệnh `openclaw`, cài mới bản stable cao nhất `${OPENCLAW_VERSION}`.
- Cả hai trường hợp đều phải kiểm tra `openclaw --version` đạt phiên bản đích trước khi chạy onboarding hoặc sửa provider.
- Không xóa `~/.openclaw`; trên máy đã có cấu hình, backup file liên quan trước khi chạy thật, rồi validate và restart Gateway sau khi cập nhật.

## Chọn model và kiểm tra trước khi chạy

- Linux/macOS: đặt `TOKEN_CODEX_MODEL_ID` thành một trong ba ID được phép; nếu không đặt thì dùng `gpt-6.2-sol`.
- Windows: truyền `-Model GPT-6.1-terra` hoặc model được phép khác. Giá trị ngoài danh sách phải bị từ chối trước khi cài đặt.
- Installer đăng ký đúng ba model vào provider `token-codex`; không tự bật provider khác từ key trong môi trường. Tham số Windows `-SkipDeepSeek` cũ chỉ còn được chấp nhận để tương thích, không bật DeepSeek khi bỏ tham số này.
- Các installer chưa có dry-run đầy đủ. Không chạy installer chỉ để xem kế hoạch: dùng `bash -n scripts/install_openclaw_linux.sh` hoặc `bash -n scripts/install_openclaw_macos.sh` để kiểm tra cú pháp. Trên Windows, kiểm tra script bằng PowerShell parser trước khi chạy thật.
- Kiểm tra chỉ đọc: `node --version` và `npm view openclaw@latest version engines --json`. Nếu Node hiện có không đạt engines thì nâng Node trước rồi rerun; không dùng `--force` để bỏ qua yêu cầu. Linux Debian/Ubuntu cài Node mới qua NodeSource `24.x`, macOS dùng Homebrew `node@24`, Windows dùng Node.js LTS đạt engines.
- Trước khi chạy thật trên máy đã có config, backup các file liên quan, kiểm tra model đích trong `/v1/models` bằng key trong bộ nhớ và không in credential.
- Input: API key qua môi trường, model và hệ điều hành. Output: config local tại `~/.openclaw/openclaw.json`, tùy chọn đăng nhập Codex trong `~/.codex/config.toml`, và log trạng thái; không ghi Google Sheet, upload hoặc gửi tin nhắn.
- Rerun bằng cùng installer và model sau khi backup; nếu lỗi thì khôi phục đúng config đã backup rồi validate trước khi restart.

## Token Codex Default Provider

Use this live OpenClaw provider shape. Replace the placeholder only at execution time from the user's environment; never save a real key in this skill:

```json
{
  "agents": {
    "defaults": {
      "model": {"primary": "token-codex/gpt-6.2-sol"},
      "models": {
        "token-codex/gpt-6.2-sol": {},
        "token-codex/GPT-6.1-terra": {},
        "token-codex/gpt-6.3-astra": {}
      }
    }
  },
  "models": {
    "mode": "merge",
    "providers": {
      "token-codex": {
        "baseUrl": "https://codex.anhlaptrinh.vn/v1",
        "apiKey": "YOUR_TOKEN_CODEX_API_KEY",
        "api": "openai-completions",
        "models": [
          {"id": "gpt-6.2-sol", "name": "gpt-6.2-sol"},
          {"id": "GPT-6.1-terra", "name": "GPT-6.1-terra"},
          {"id": "gpt-6.3-astra", "name": "gpt-6.3-astra"}
        ]
      }
    }
  }
}
```

After writing the provider, restrict the private config file to the current user where supported, run `openclaw config validate`, restart the gateway, and verify `openclaw models list` contains `token-codex/gpt-6.2-sol`.

### Windows

Run from PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File C:\Users\nhuan\.codex\skills\cai-dat-openclaw-windows-mac-linux-emtroly\scripts\install_openclaw_windows.ps1
```

After install/upgrade, install or open official Codex CLI manually only when the teacher/student is ready, then run:

```powershell
codex logout
codex login
```

If browser login is inconvenient, use the Codex CLI device flow, not OpenClaw's provider flag:

```powershell
codex login --device-auth
```

To configure Token Codex, Telegram bot, and full owner permissions in one pass on Windows, set the environment variables in your current PowerShell session (or User environment) before running:

```powershell
$env:TOKEN_CODEX_API_KEY = "Nhap_API_Cua_Ban"
$env:TELEGRAM_BOT_TOKEN = "Nhap_Telegram_Bot_Token"
$env:TELEGRAM_OWNER_ID = "Nhap_Telegram_Owner_ID"
powershell -ExecutionPolicy Bypass -File .\scripts\install_openclaw_windows.ps1
```

Or persist the user environment variable before opening a new PowerShell window:

```powershell
[Environment]::SetEnvironmentVariable("TOKEN_CODEX_API_KEY", "Nhap_API_Cua_Ban", "User")
```

Open a new PowerShell window after setting user environment variables.

If Windows shows a UAC/admin prompt while `winget` installs Node.js or Python, tell the user to approve it.

### macOS/MacBook

Run from Terminal:

```bash
chmod +x ~/.codex/skills/cai-dat-openclaw-windows-mac-linux-emtroly/scripts/install_openclaw_macos.sh
~/.codex/skills/cai-dat-openclaw-windows-mac-linux-emtroly/scripts/install_openclaw_macos.sh
```

After install/upgrade, install or open official Codex CLI manually only when the teacher/student is ready, then run:

```bash
codex logout
codex login
```

To configure Token Codex, Telegram bot, and full owner permissions in one pass on macOS, export:

```bash
export TOKEN_CODEX_API_KEY="Nhap_API_Cua_Ban"
export TELEGRAM_BOT_TOKEN="Nhap_Telegram_Bot_Token"
export TELEGRAM_OWNER_ID="Nhap_Telegram_Owner_ID"
```

If Homebrew is missing, the script installs it. If macOS asks for the login password during Homebrew setup, tell the user to enter the Mac login password.

### Linux

Run from Terminal:

```bash
chmod +x ~/.codex/skills/cai-dat-openclaw-windows-mac-linux-emtroly/scripts/install_openclaw_linux.sh
~/.codex/skills/cai-dat-openclaw-windows-mac-linux-emtroly/scripts/install_openclaw_linux.sh
```

After install/upgrade, install or open official Codex CLI manually only when the teacher/student is ready, then run:

```bash
codex logout
codex login
```

If the machine is headless or browser callback is inconvenient, use:

```bash
codex login --device-auth
```

To configure Token Codex, Telegram bot, and full owner permissions in one pass on Linux, export:

```bash
export TOKEN_CODEX_API_KEY="Nhap_API_Cua_Ban"
export TELEGRAM_BOT_TOKEN="Nhap_Telegram_Bot_Token"
export TELEGRAM_OWNER_ID="Nhap_Telegram_Owner_ID"
```

### Verify

After installation, verify:

```bash
node -v
npm -v
python3 --version
python3 -m pip --version
openclaw --version
openclaw gateway status
openclaw models auth list
openclaw models list
openclaw approvals get --json
openclaw channels status
node scripts/configure_owner_full_access.js --check
```

If official Codex CLI is already installed, verify it separately:

```bash
codex --version
codex login status
```

Report the final dashboard link exactly as `http://127.0.0.1:18789/`.
When Token Codex was configured, also report the Base URL `https://codex.anhlaptrinh.vn/v1` and primary model `token-codex/gpt-6.2-sol`, but never report any part of the API key.

## Manual Fallbacks

Use these Windows commands only when the bundled PowerShell script cannot run:

```powershell
winget install --id OpenJS.NodeJS.LTS --exact --accept-package-agreements --accept-source-agreements --disable-interactivity
winget install --id Python.Python.3.12 --exact --accept-package-agreements --accept-source-agreements --disable-interactivity
python -m ensurepip --upgrade
python -m pip install --upgrade pip
npm install --engine-strict -g openclaw@latest
openclaw onboard --non-interactive --accept-risk --mode local --auth-choice skip --skip-channels --skip-search --skip-skills --install-daemon --skip-health --gateway-bind loopback --gateway-auth token --gateway-port 18789 --gateway-token chatbot
openclaw config set gateway.auth.token chatbot
openclaw gateway restart
openclaw gateway status
```

Use these macOS commands only when the bundled shell script cannot run:

```bash
if ! command -v brew >/dev/null 2>&1; then
  NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
fi
brew install node@24 python
export PATH="$(brew --prefix node@24)/bin:$PATH"
python3 -m ensurepip --upgrade || true
python3 -m pip install --upgrade pip --break-system-packages || python3 -m pip install --upgrade pip
npm install --engine-strict -g openclaw@latest
openclaw onboard --non-interactive --accept-risk --mode local --auth-choice skip --skip-channels --skip-search --skip-skills --install-daemon --skip-health --gateway-bind loopback --gateway-auth token --gateway-port 18789 --gateway-token chatbot
openclaw config set gateway.auth.token chatbot
openclaw gateway restart
openclaw gateway status
```

Use these Linux commands only when the bundled shell script cannot run:

```bash
sudo apt-get update
sudo apt-get install -y curl ca-certificates python3 python3-pip
curl -fsSL https://deb.nodesource.com/setup_24.x | sudo -E bash -
sudo apt-get install -y nodejs
sudo npm install --engine-strict -g openclaw@latest
openclaw onboard --non-interactive --accept-risk --mode local --auth-choice skip --skip-channels --skip-search --skip-skills --install-daemon --skip-health --gateway-bind loopback --gateway-auth token --gateway-port 18789 --gateway-token chatbot
openclaw config set gateway.auth.token chatbot
openclaw gateway restart
openclaw gateway status
```

## Weak Computer Guidance

For low-spec machines, keep OpenClaw as a local gateway and workflow coordinator only:

- Do not run local LLM/Ollama on weak machines.
- Use API-based models instead of local models.
- Enable only the channels needed for the lesson.
- Keep the gateway loopback-only unless the user understands LAN/public exposure.
- For 24/7 reliability, suggest a VPS or a small always-on mini PC instead of a student laptop.

## Security

Do not copy real API keys, bot tokens, OpenClaw generated tokens, logs, credentials, browser profiles, or `.openclaw` private state into the skill. Use placeholders such as `Nhap_API_Cua_Ban` for examples. The requested default token `chatbot` is allowed only for local loopback setups.

Codex/OpenAI account install and login must be done manually with official Codex CLI (`codex login` or `codex login --device-auth`) after OpenClaw installation. That login creates local auth cache such as `~/.codex/auth.json` or OS credential-store entries. Treat those as secrets and never copy them into Git, a skill folder, tickets, or chat.

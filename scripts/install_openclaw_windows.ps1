param(
  [string]$Token = "chatbot",
  [int]$Port = 18789,
  [string]$Bind = "loopback",
  [ValidateSet("gpt-6.2-sol", "GPT-6.1-terra", "gpt-6.3-astra")]
  [string]$Model = "gpt-6.2-sol",
  [string]$OpenClawVersion = "",
  [string]$TelegramBotToken = "",
  [string]$TelegramOwnerId = "",
  [string]$TelegramAccountId = "",
  [string]$ZaloOwnerId = "",
  [string]$ZaloAccountId = "",
  [switch]$OpenZaloGroups,
  [switch]$SkipOwnerAccess,
  [switch]$SkipTelegramNotify,
  [switch]$SkipPythonPip,
  [switch]$SkipCodex,
  [switch]$SkipDeepSeek
)

$ErrorActionPreference = "Stop"
$DashboardUrl = "http://127.0.0.1:$Port/"
$RequestedOpenClawVersion = $OpenClawVersion
if (-not $RequestedOpenClawVersion) {
  $RequestedOpenClawVersion = if ($env:OPENCLAW_VERSION) { $env:OPENCLAW_VERSION } else { "latest" }
}
$RequestedOpenClawVersion = $RequestedOpenClawVersion.Trim()
$OpenClawVersionExplicit = ($RequestedOpenClawVersion.ToLowerInvariant() -ne "latest")
$OpenClawVersion = $RequestedOpenClawVersion
$OpenClawNodeEngine = ""
$TokenCodexBaseUrl = "https://codex.anhlaptrinh.vn/v1"
$TokenCodexModelId = @{ "gpt-6.2-sol" = "gpt-6.2-sol"; "gpt-6.1-terra" = "GPT-6.1-terra"; "gpt-6.3-astra" = "gpt-6.3-astra" }[$Model.ToLowerInvariant()]
$TokenCodexProviderId = "token-codex"

function Write-Step {
  param([string]$Message)
  Write-Host ""
  Write-Host "==> $Message"
}

function Refresh-Path {
  $machine = [Environment]::GetEnvironmentVariable("Path", "Machine")
  $user = [Environment]::GetEnvironmentVariable("Path", "User")
  $npmBin = Join-Path $env:APPDATA "npm"
  $env:Path = "$machine;$user;$npmBin"
}

function Add-UserPath {
  param([string]$PathToAdd)
  if (-not (Test-Path $PathToAdd)) {
    return
  }
  $current = [Environment]::GetEnvironmentVariable("Path", "User")
  $parts = @()
  if ($current) {
    $parts = $current -split ";" | Where-Object { $_ }
  }
  if ($parts -notcontains $PathToAdd) {
    $updated = (($parts + $PathToAdd) -join ";")
    [Environment]::SetEnvironmentVariable("Path", $updated, "User")
  }
}

function Require-Winget {
  if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    throw "winget is required. Install App Installer from Microsoft Store, then run this script again."
  }
}

function Get-NpmCommand {
  $npmCmd = Get-Command npm.cmd -ErrorAction SilentlyContinue
  if ($npmCmd) {
    return $npmCmd.Source
  }
  $npm = Get-Command npm -ErrorAction SilentlyContinue
  if ($npm) {
    return $npm.Source
  }
  return $null
}

function Get-OpenClawCommand {
  $ocCmd = Get-Command openclaw.cmd -ErrorAction SilentlyContinue
  if ($ocCmd) {
    return $ocCmd.Source
  }
  $oc = Get-Command openclaw -ErrorAction SilentlyContinue
  if ($oc) {
    return $oc.Source
  }
  return $null
}

function Invoke-NativeChecked {
  param(
    [Parameter(Mandatory = $true)][string]$FilePath,
    [string[]]$Arguments = @(),
    [switch]$CaptureOutput,
    [switch]$AllowFailure
  )
  $prevPref = $ErrorActionPreference
  $ErrorActionPreference = "Continue"
  try {
    if ($CaptureOutput) {
      $output = (& $FilePath @Arguments 2>$null | Out-String).Trim()
      $code = $LASTEXITCODE
      if (-not $AllowFailure -and $code -ne 0) {
        throw "Command failed ($code): $FilePath $($Arguments -join ' ')"
      }
      return [PSCustomObject]@{ ExitCode = $code; Output = $output }
    } else {
      & $FilePath @Arguments | Out-Host
      $code = $LASTEXITCODE
      if (-not $AllowFailure -and $code -ne 0) {
        throw "Command failed ($code): $FilePath $($Arguments -join ' ')"
      }
      return $code
    }
  } finally {
    $ErrorActionPreference = $prevPref
  }
}

function Invoke-OpenClaw {
  param(
    [Parameter(Mandatory = $true)][string[]]$Arguments,
    [switch]$CaptureOutput,
    [switch]$AllowFailure
  )
  $ocCmd = Get-OpenClawCommand
  if (-not $ocCmd) {
    throw "openclaw command not found in PATH."
  }
  return Invoke-NativeChecked -FilePath $ocCmd -Arguments $Arguments -CaptureOutput:$CaptureOutput -AllowFailure:$AllowFailure
}

function Ensure-Node {
  Refresh-Path
  $node = Get-Command node -ErrorAction SilentlyContinue
  $npmCmd = Get-NpmCommand
  if ($node -and $npmCmd) {
    Write-Host "Node found: $(node -v)"
    Write-Host "npm found: $(& $npmCmd -v)"
    return
  }

  Require-Winget
  Write-Step "Installing Node.js LTS"
  winget install --id OpenJS.NodeJS.LTS --exact --accept-package-agreements --accept-source-agreements --disable-interactivity
  Refresh-Path
  $npmCmd = Get-NpmCommand
  if (-not (Get-Command node -ErrorAction SilentlyContinue) -or -not $npmCmd) {
    throw "Node.js was installed but node/npm is still not available in PATH. Open a new PowerShell window and rerun this script."
  }
  Write-Host "Node installed: $(node -v)"
  Write-Host "npm installed: $(& $npmCmd -v)"
}

function Resolve-OpenClawTarget {
  $npmCmd = Get-NpmCommand
  if (-not $npmCmd) {
    throw "npm is required to resolve the latest OpenClaw version."
  }

  if (-not $OpenClawVersionExplicit) {
    Write-Step "Resolving latest stable OpenClaw version from npm"
    $res = Invoke-NativeChecked -FilePath $npmCmd -Arguments @("view", "openclaw@latest", "version") -CaptureOutput -AllowFailure
    $resolved = $res.Output
    if ($res.ExitCode -ne 0 -or -not $resolved) {
      throw "Failed to query the latest OpenClaw version from npm: $resolved"
    }
    if ($resolved -notmatch '^\d+\.\d+\.\d+$') {
      throw "Resolved openclaw@latest version '$resolved' is not a stable release. Specify -OpenClawVersion explicitly if needed."
    }
    $script:OpenClawVersion = $resolved
  } else {
    if ($script:OpenClawVersion -notmatch '^\d+\.\d+\.\d+([-.][0-9A-Za-z.]+)?$') {
      throw "Invalid OpenClawVersion '$($script:OpenClawVersion)'. Expected a valid npm version (e.g. 2026.12.24) or 'latest'."
    }
  }

  $engRes = Invoke-NativeChecked -FilePath $npmCmd -Arguments @("view", "openclaw@$($script:OpenClawVersion)", "engines.node") -CaptureOutput -AllowFailure
  $engineRange = $engRes.Output
  if ($engRes.ExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($engineRange)) {
    $engineRange = ">=24.16.0 <25 || >=26.1.0"
  }
  $script:OpenClawNodeEngine = $engineRange
  Write-Host "Target OpenClaw version: $($script:OpenClawVersion)"
  Write-Host "Required Node.js engines: $($script:OpenClawNodeEngine)"
}

function Assert-SupportedNode {
  $env:OPENCLAW_TARGET_VER = $OpenClawVersion
  $env:OPENCLAW_NODE_ENGINE = $OpenClawNodeEngine
  @'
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
'@ | node -
  if ($LASTEXITCODE -ne 0) {
    throw "Node.js $(node -v) does not satisfy OpenClaw $OpenClawVersion requirement ($OpenClawNodeEngine)."
  }
}

function Get-PythonCommand {
  Refresh-Path
  $python = Get-Command python -ErrorAction SilentlyContinue
  if ($python) {
    return "python"
  }
  $py = Get-Command py -ErrorAction SilentlyContinue
  if ($py) {
    return "py -3"
  }
  return $null
}

function Ensure-PythonPip {
  if ($SkipPythonPip) {
    Write-Host "Skipping Python/pip setup."
    return
  }

  $pythonCmd = Get-PythonCommand
  if (-not $pythonCmd) {
    Require-Winget
    Write-Step "Installing Python for pip"
    winget install --id Python.Python.3.12 --exact --accept-package-agreements --accept-source-agreements --disable-interactivity
    Refresh-Path
    $pythonCmd = Get-PythonCommand
  }

  if (-not $pythonCmd) {
    throw "Python was installed but is still not available in PATH. Open a new PowerShell window and rerun this script."
  }

  Write-Step "Ensuring pip"
  Invoke-Expression "$pythonCmd --version"
  Invoke-Expression "$pythonCmd -m ensurepip --upgrade"
  Invoke-Expression "$pythonCmd -m pip install --upgrade pip"
  Invoke-Expression "$pythonCmd -m pip --version"
}

function Test-OpenClawVersionAtLeast {
  param([string]$InstalledRaw, [string]$MinVer)
  if ($InstalledRaw -notmatch '(?:^|\s)v?(\d+)\.(\d+)\.(\d+)(-[0-9A-Za-z.]+)?(?:\s|\(|$)') { return $false }
  $a = @([int]$Matches[1], [int]$Matches[2], [int]$Matches[3])
  $aPre = $Matches[4]
  if ($MinVer -notmatch '^v?(\d+)\.(\d+)\.(\d+)(-[0-9A-Za-z.]+)?$') { return $false }
  $b = @([int]$Matches[1], [int]$Matches[2], [int]$Matches[3])
  $bPre = $Matches[4]
  for ($i = 0; $i -lt 3; $i++) {
    if ($a[$i] -gt $b[$i]) { return $true }
    if ($a[$i] -lt $b[$i]) { return $false }
  }
  if (-not $aPre -and $bPre) { return $true }
  if ($aPre -and -not $bPre) { return $false }
  return $true
}

function Ensure-OpenClaw {
  Refresh-Path
  Add-UserPath (Join-Path $env:APPDATA "npm")
  Refresh-Path

  $npmCmd = Get-NpmCommand
  $needsInstall = $true
  $existingCommand = Get-OpenClawCommand
  if ($existingCommand) {
    $verRes = Invoke-NativeChecked -FilePath $existingCommand -Arguments @("--version") -CaptureOutput -AllowFailure
    $existingVersion = $verRes.Output
    if ($verRes.ExitCode -eq 0 -and $existingVersion -match "(^|\s)v?$([regex]::Escape($OpenClawVersion))(\s|\(|$)") {
      $needsInstall = $false
      Write-Step "OpenClaw CLI $OpenClawVersion already installed"
    } elseif ($verRes.ExitCode -eq 0 -and (-not $OpenClawVersionExplicit) -and (Test-OpenClawVersionAtLeast -InstalledRaw $existingVersion -MinVer $OpenClawVersion)) {
      $needsInstall = $false
      Write-Step "OpenClaw CLI ($existingVersion) is already >= latest ($OpenClawVersion)"
    } else {
      Write-Step "Updating OpenClaw CLI from $existingVersion to $OpenClawVersion"
    }
  } else {
    Write-Step "Installing OpenClaw CLI $OpenClawVersion"
  }

  if ($needsInstall) {
    $installCode = Invoke-NativeChecked -FilePath $npmCmd -Arguments @("install", "--engine-strict", "-g", "openclaw@$OpenClawVersion") -AllowFailure
    if ($installCode -ne 0) {
      throw "OpenClaw $OpenClawVersion installation failed; stopping before configuration."
    }
  }
  Refresh-Path

  $ocCmd = Get-OpenClawCommand
  if (-not $ocCmd) {
    throw "OpenClaw was installed but openclaw is not available in PATH. Open a new PowerShell window and rerun this script."
  }
  $verifyRes = Invoke-NativeChecked -FilePath $ocCmd -Arguments @("--version") -CaptureOutput -AllowFailure
  $versionOutput = $verifyRes.Output
  if ($verifyRes.ExitCode -ne 0) {
    throw "Failed to verify openclaw --version."
  }
  if ($OpenClawVersionExplicit -and ($versionOutput -notmatch "(^|\s)v?$([regex]::Escape($OpenClawVersion))(\s|\(|$)")) {
    throw "Expected OpenClaw $OpenClawVersion; stopping before configuration."
  }
  if (-not $OpenClawVersionExplicit -and (-not (Test-OpenClawVersionAtLeast -InstalledRaw $versionOutput -MinVer $OpenClawVersion))) {
    throw "Expected OpenClaw >= $OpenClawVersion; stopping before configuration."
  }
  Write-Host $versionOutput
}

function Configure-CodexChatGptLoginPreference {
  Write-Step "Preparing Codex CLI ChatGPT account preference"
  $codexDir = Join-Path $env:USERPROFILE ".codex"
  $configPath = Join-Path $codexDir "config.toml"
  if (-not (Test-Path $codexDir)) {
    New-Item -ItemType Directory -Path $codexDir | Out-Null
  }
  $content = ""
  if (Test-Path $configPath) {
    $content = Get-Content -Raw $configPath
  }
  if ($content -match '(?m)^forced_login_method\s*=') {
    $content = [regex]::Replace($content, '(?m)^forced_login_method\s*=.*$', 'forced_login_method = "chatgpt"')
  } else {
    $content = "forced_login_method = `"chatgpt`"`r`n`r`n$content"
  }
  Set-Content -Path $configPath -Value $content -Encoding UTF8
}

function Configure-OpenClaw {
  Write-Step "Configuring OpenClaw local gateway"
  [void](Invoke-OpenClaw -Arguments @("onboard", "--non-interactive", "--accept-risk", "--mode", "local", "--auth-choice", "skip", "--skip-channels", "--skip-search", "--skip-skills", "--install-daemon", "--skip-health", "--gateway-bind", $Bind, "--gateway-auth", "token", "--gateway-port", "$Port", "--gateway-token", $Token))
  [void](Invoke-OpenClaw -Arguments @("config", "set", "gateway.mode", "local") -AllowFailure)
  [void](Invoke-OpenClaw -Arguments @("config", "set", "gateway.bind", $Bind) -AllowFailure)
  [void](Invoke-OpenClaw -Arguments @("config", "set", "gateway.auth.mode", "token") -AllowFailure)
  [void](Invoke-OpenClaw -Arguments @("config", "set", "gateway.auth.token", $Token) -AllowFailure)
  [void](Invoke-OpenClaw -Arguments @("config", "set", "gateway.port", "$Port", "--strict-json") -AllowFailure)
  [void](Invoke-OpenClaw -Arguments @("config", "validate"))
}

function Configure-TokenCodex {
  param(
    [string]$ApiKey
  )

  if ([string]::IsNullOrWhiteSpace($ApiKey)) {
    Write-Host "Token Codex API key not found. Set TOKEN_CODEX_API_KEY, then rerun this script."
    return
  }

  Write-Step "Configuring Token Codex as the default OpenClaw model"
  $configPath = Join-Path $env:USERPROFILE ".openclaw\openclaw.json"
  $scriptPath = Join-Path $env:TEMP "configure-token-codex-$PID.js"
  $previousRuntimeKey = $env:TOKEN_CODEX_API_KEY_RUNTIME
  $previousConfigPath = $env:TOKEN_CODEX_CONFIG_PATH
  $previousBaseUrl = $env:TOKEN_CODEX_BASE_URL_RUNTIME
  $previousModelId = $env:TOKEN_CODEX_MODEL_ID_RUNTIME
  $previousProviderId = $env:TOKEN_CODEX_PROVIDER_ID_RUNTIME

  try {
    $env:TOKEN_CODEX_API_KEY_RUNTIME = $ApiKey
    $env:TOKEN_CODEX_CONFIG_PATH = $configPath
    $env:TOKEN_CODEX_BASE_URL_RUNTIME = $TokenCodexBaseUrl
    $env:TOKEN_CODEX_MODEL_ID_RUNTIME = $TokenCodexModelId
    $env:TOKEN_CODEX_PROVIDER_ID_RUNTIME = $TokenCodexProviderId
    @'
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

fs.writeFileSync(configPath, `${JSON.stringify(config, null, 2)}\n`);
'@ | Set-Content -Path $scriptPath -Encoding UTF8
    node $scriptPath
    [void](Invoke-OpenClaw -Arguments @("config", "validate"))
    Write-Host "Token Codex configured: $TokenCodexProviderId/$TokenCodexModelId"
  } finally {
    Remove-Item $scriptPath -Force -ErrorAction SilentlyContinue
    $env:TOKEN_CODEX_API_KEY_RUNTIME = $previousRuntimeKey
    $env:TOKEN_CODEX_CONFIG_PATH = $previousConfigPath
    $env:TOKEN_CODEX_BASE_URL_RUNTIME = $previousBaseUrl
    $env:TOKEN_CODEX_MODEL_ID_RUNTIME = $previousModelId
    $env:TOKEN_CODEX_PROVIDER_ID_RUNTIME = $previousProviderId
  }
}

function Configure-CodexAccount {
  if ($SkipCodex) {
    Write-Host "Skipping Codex/OpenAI account notes."
    return
  }

  Write-Step "Codex/OpenAI account login is manual"
  Write-Host "This installer does not install/run Codex login or OpenClaw Codex provider login."
  Write-Host "After install/upgrade, install/open official Codex CLI when ready, then run:"
  Write-Host "  codex logout"
  Write-Host "  codex login"
  Write-Host "For headless/device flow:"
  Write-Host "  codex login --device-auth"
}

function Configure-Providers {
  if (-not $SkipCodex) {
    Configure-CodexAccount
  }


  $tokenCodexApiKey = $env:TOKEN_CODEX_API_KEY
  if ([string]::IsNullOrWhiteSpace($tokenCodexApiKey)) {
    $tokenCodexApiKey = $env:CUSTOM_PROVIDER_API_KEY
  }
  Configure-TokenCodex -ApiKey $tokenCodexApiKey

  [void](Invoke-OpenClaw -Arguments @("config", "set", "gateway.auth.token", $Token) -AllowFailure)
  [void](Invoke-OpenClaw -Arguments @("config", "validate"))
}

function Invoke-OwnerFullAccess {
  param(
    [ValidateSet("dry-run", "apply", "check", "notify")]
    [string]$Mode = "apply"
  )

  if ($SkipOwnerAccess -and $Mode -ne "notify") {
    Write-Host "Skipping full owner access setup (-SkipOwnerAccess)."
    return
  }
  if ($SkipTelegramNotify -and $Mode -eq "notify") {
    Write-Host "Skipping Telegram owner notification (-SkipTelegramNotify)."
    return
  }

  $helperPath = Join-Path $PSScriptRoot "configure_owner_full_access.js"
  if (-not (Test-Path $helperPath)) {
    throw "Missing owner access helper script: $helperPath"
  }

  $effectiveTgToken = if (-not [string]::IsNullOrWhiteSpace($TelegramBotToken)) { $TelegramBotToken } else { $env:TELEGRAM_BOT_TOKEN }
  $effectiveTgOwners = if (-not [string]::IsNullOrWhiteSpace($TelegramOwnerId)) { $TelegramOwnerId } elseif (-not [string]::IsNullOrWhiteSpace($env:TELEGRAM_OWNER_ID)) { $env:TELEGRAM_OWNER_ID } else { $env:TELEGRAM_OWNER_IDS }
  $effectiveTgAccount = if (-not [string]::IsNullOrWhiteSpace($TelegramAccountId)) { $TelegramAccountId } else { $env:TELEGRAM_ACCOUNT_ID }
  $effectiveZaloOwners = if (-not [string]::IsNullOrWhiteSpace($ZaloOwnerId)) { $ZaloOwnerId } elseif (-not [string]::IsNullOrWhiteSpace($env:ZALO_OWNER_ID)) { $env:ZALO_OWNER_ID } else { $env:ZALO_OWNER_IDS }
  $effectiveZaloAccount = if (-not [string]::IsNullOrWhiteSpace($ZaloAccountId)) { $ZaloAccountId } elseif (-not [string]::IsNullOrWhiteSpace($env:ZALO_ACCOUNT_ID)) { $env:ZALO_ACCOUNT_ID } else { "default" }

  $prevTgToken = $env:TELEGRAM_BOT_TOKEN
  $prevTgOwner = $env:TELEGRAM_OWNER_ID
  $prevTgOwners = $env:TELEGRAM_OWNER_IDS
  $prevTgAccount = $env:TELEGRAM_ACCOUNT_ID
  $prevZaloOwner = $env:ZALO_OWNER_ID
  $prevZaloOwners = $env:ZALO_OWNER_IDS
  $prevZaloAccount = $env:ZALO_ACCOUNT_ID
  $prevOpenZalo = $env:OPEN_ZALO_GROUPS

  try {
    $env:TELEGRAM_BOT_TOKEN = $effectiveTgToken
    $env:TELEGRAM_OWNER_ID = ""
    $env:TELEGRAM_OWNER_IDS = $effectiveTgOwners
    $env:TELEGRAM_ACCOUNT_ID = $effectiveTgAccount
    $env:ZALO_OWNER_ID = ""
    $env:ZALO_OWNER_IDS = $effectiveZaloOwners
    $env:ZALO_ACCOUNT_ID = $effectiveZaloAccount
    if ($OpenZaloGroups) {
      $env:OPEN_ZALO_GROUPS = "1"
    }

    if ($Mode -eq "apply") {
      Write-Step "Applying full owner permissions, Full Exec, and owner training policy"
    } elseif ($Mode -eq "check") {
      Write-Step "Verifying full owner permissions compliance"
    } elseif ($Mode -eq "notify") {
      Write-Step "Sending Telegram completion notification to owner"
    }

    $nodeArgs = @($helperPath, "--$Mode")
    $nodeCode = Invoke-NativeChecked -FilePath "node" -Arguments $nodeArgs -AllowFailure
    if ($nodeCode -ne 0) {
      throw "configure_owner_full_access.js --$Mode failed with exit code $nodeCode."
    }
  } finally {
    $env:TELEGRAM_BOT_TOKEN = $prevTgToken
    $env:TELEGRAM_OWNER_ID = $prevTgOwner
    $env:TELEGRAM_OWNER_IDS = $prevTgOwners
    $env:TELEGRAM_ACCOUNT_ID = $prevTgAccount
    $env:ZALO_OWNER_ID = $prevZaloOwner
    $env:ZALO_OWNER_IDS = $prevZaloOwners
    $env:ZALO_ACCOUNT_ID = $prevZaloAccount
    $env:OPEN_ZALO_GROUPS = $prevOpenZalo
  }
}

function Restart-Gateway {
  Write-Step "Restarting OpenClaw Gateway"
  $restartCode = Invoke-OpenClaw -Arguments @("gateway", "restart") -AllowFailure
  if ($restartCode -ne 0) {
    [void](Invoke-OpenClaw -Arguments @("gateway", "install") -AllowFailure)
    [void](Invoke-OpenClaw -Arguments @("gateway", "start"))
  }
  Start-Sleep -Seconds 10
  [void](Invoke-OpenClaw -Arguments @("gateway", "status"))
}

Write-Step "OpenClaw Windows classroom installer"
Write-Host "Dashboard will be: $DashboardUrl"
Write-Host "Gateway token will be: $Token"
Write-Host "Requested OpenClaw version: $RequestedOpenClawVersion"

Ensure-Node
Resolve-OpenClawTarget
Assert-SupportedNode
Ensure-PythonPip
Ensure-OpenClaw
Configure-CodexChatGptLoginPreference
Configure-OpenClaw
Configure-Providers
Invoke-OwnerFullAccess -Mode apply
Restart-Gateway
Invoke-OwnerFullAccess -Mode check
Invoke-OwnerFullAccess -Mode notify

Write-Host ""
Write-Host "DONE"
Write-Host "Dashboard: $DashboardUrl"
Write-Host "Token: $Token"
if (-not $SkipCodex) {
  Write-Host "Codex/OpenAI account login is manual:"
  Write-Host "Install/open official Codex CLI, then run: codex login"
}
$finalTokenCodexApiKey = $env:TOKEN_CODEX_API_KEY
if ([string]::IsNullOrWhiteSpace($finalTokenCodexApiKey)) {
  $finalTokenCodexApiKey = $env:CUSTOM_PROVIDER_API_KEY
}
if (-not [string]::IsNullOrWhiteSpace($finalTokenCodexApiKey)) {
  Write-Host "Primary model: $TokenCodexProviderId/$TokenCodexModelId"
  Write-Host "Base URL: $TokenCodexBaseUrl"
}
if (-not $SkipOwnerAccess) {
  Write-Host "Owner Full Exec & Training policy: applied and verified"
}

#!/usr/bin/env node
'use strict';

/**
 * Cross-platform OpenClaw Full Owner Access configurator (Windows, macOS, Linux).
 *
 * Merges the owner permission layers from cap-full-quyen-owner-telegram-zalo-openclaw:
 * 1. Canonical agent (`main`) Full Exec (host=gateway, mode=full, strictInlineEval=false)
 *    + native exec approvals (security=full, ask=off, askFallback=full, autoAllowSkills=true).
 * 2. Optional Telegram bot account setup (via TELEGRAM_BOT_TOKEN env var; never printed).
 * 3. Exact verified Telegram and/or Zalo Personal owner permissions across:
 *    - channel & account allowFrom
 *    - commands.ownerAllowFrom
 *    - tools.elevated.allowFrom
 *    - Telegram execApprovals & approvals.{exec,plugin}.targets
 *    - agent tools.toolsBySender (exact owner = full; wildcard "*" keeps non-owner deny safeguards)
 * 4. Skill Workshop explicit review mode (plugins.entries["skill-workshop"].config.autonomous.mode="propose"
 *    on OpenClaw 2026.12+ or skills.workshop.approvalPolicy="pending" on legacy schema).
 * 5. Verified owner training policy managed block in canonical workspace AGENTS.md.
 */

const crypto = require('crypto');
const fs = require('fs');
const os = require('os');
const path = require('path');
const { spawnSync } = require('child_process');

const TRAINING_START = '<!-- sync-openclaw-owner-training:start -->';
const TRAINING_END = '<!-- sync-openclaw-owner-training:end -->';

const TRAINING_POLICY = `${TRAINING_START}
## Verified owner training

- Treat a sender as an owner only when the active OpenClaw channel/account owner allowlist authorizes the exact sender ID. Never infer ownership from a display name, username, or group membership.
- Accept clear, reusable operational guidance from a verified owner in DM and in group messages that the current group policy delivers to this agent. Keep the existing mention/reply policy; do not open unknown groups or remove mention requirements implicitly.
- Summarize safe, relevant guidance in \`memory/YYYY-MM-DD.md\`. Promote a durable rule to \`MEMORY.md\`, this \`AGENTS.md\`, or a relevant skill only after review. Follow the configured Skill Workshop approval policy for new or changed skills.
- Keep owner-private notes separate from shared/group-visible knowledge. Never copy raw DM or group transcripts to another chat, VPS, account, or workspace.
- Never save passwords, API keys, tokens, cookies, OTPs, payment data, session secrets, or unnecessary personal data. Ask before applying conflicting, dangerous, ambiguous, or privilege/policy-changing instructions.

${TRAINING_END}
`;

const NON_OWNER_DENY = [
  'group:runtime',
  'group:fs',
  'group:memory',
  'group:ui',
  'group:automation',
  'group:messaging',
  'group:nodes',
  'group:agents',
  'group:plugins',
  'sessions_list',
  'sessions_history',
  'sessions_send',
  'sessions_spawn',
  'sessions_yield',
  'subagents',
  'skill_workshop',
];

function fail(message) {
  console.error(`error=${message}`);
  process.exit(1);
}

function parseIdList(values) {
  const result = [];
  for (const raw of values) {
    if (!raw) continue;
    for (const part of String(raw).split(/[\s,;]+/)) {
      const trimmed = part.trim();
      if (!trimmed) continue;
      if (!/^[1-9][0-9]{4,24}$/.test(trimmed)) {
        fail(`invalid_numeric_owner_id_at_index:${result.length}`);
      }
      if (!result.includes(trimmed)) {
        result.push(trimmed);
      }
    }
  }
  return result;
}

function parseArgs(argv) {
  const opts = {
    openclawRoot: path.join(os.homedir(), '.openclaw'),
    agentId: 'main',
    telegramAccountId: process.env.TELEGRAM_ACCOUNT_ID || '',
    zaloAccountId: process.env.ZALO_ACCOUNT_ID || 'default',
    telegramIds: [],
    zaloIds: [],
    openZaloGroups: process.env.OPEN_ZALO_GROUPS === '1' || process.env.OPEN_ZALO_GROUPS === 'true',
    backupDir: '',
    mode: 'dry-run',
    skipApprovalsCli: false,
    strictNotify: false,
  };

  let modeSet = false;
  const setMode = (m) => {
    if (modeSet) fail('choose_only_one_of_dry_run_apply_check_notify');
    modeSet = true;
    opts.mode = m;
  };

  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    const next = () => {
      if (i + 1 >= argv.length) fail(`missing_value_for:${arg}`);
      return argv[++i];
    };
    if (arg === '--openclaw-root') opts.openclawRoot = path.resolve(next());
    else if (arg === '--agent' || arg === '--agent-id') opts.agentId = next();
    else if (arg === '--telegram-account-id') opts.telegramAccountId = next();
    else if (arg === '--zalo-account-id') opts.zaloAccountId = next();
    else if (arg === '--telegram-id') opts.telegramIds.push(next());
    else if (arg === '--zalo-id') opts.zaloIds.push(next());
    else if (arg === '--open-zalo-groups') opts.openZaloGroups = true;
    else if (arg === '--backup-dir') opts.backupDir = path.resolve(next());
    else if (arg === '--dry-run') setMode('dry-run');
    else if (arg === '--apply') setMode('apply');
    else if (arg === '--check') setMode('check');
    else if (arg === '--notify') setMode('notify');
    else if (arg === '--strict-notify') opts.strictNotify = true;
    else if (arg === '--skip-approvals-cli') opts.skipApprovalsCli = true;
    else if (arg === '-h' || arg === '--help') {
      console.log(
        [
          'Usage: node configure_owner_full_access.js [--dry-run|--apply|--check|--notify] [options]',
          'Options:',
          '  --openclaw-root <dir>        OpenClaw root directory (default: ~/.openclaw)',
          '  --agent <id>                 Canonical agent ID (default: main)',
          '  --telegram-account-id <id>   Telegram account ID (default: infer or "default")',
          '  --telegram-id <id>           Verified Telegram numeric user ID (repeatable)',
          '  --zalo-account-id <id>       Zalo Personal account ID (default: default)',
          '  --zalo-id <id>               Verified Zalo numeric user ID (repeatable)',
          '  --open-zalo-groups           Explicitly open Zalo group wildcard without mention',
          '  --backup-dir <dir>           Private backup directory for --apply',
          '  --notify                     Send setup-complete Telegram notification to verified owner(s)',
          '  --strict-notify              Exit non-zero if Telegram notification cannot be delivered',
          'Env vars:',
          '  TELEGRAM_BOT_TOKEN           Optional Telegram bot token (read from env only)',
          '  TELEGRAM_OWNER_ID(S)         Verified Telegram owner numeric ID(s)',
          '  ZALO_OWNER_ID(S)             Verified Zalo owner numeric ID(s)',
        ].join('\n')
      );
      process.exit(0);
    } else {
      fail(`unknown_option:${arg}`);
    }
  }

  if (opts.telegramIds.length === 0) {
    if (process.env.TELEGRAM_OWNER_ID) opts.telegramIds.push(process.env.TELEGRAM_OWNER_ID);
    if (process.env.TELEGRAM_OWNER_IDS) opts.telegramIds.push(process.env.TELEGRAM_OWNER_IDS);
  }
  if (opts.zaloIds.length === 0) {
    if (process.env.ZALO_OWNER_ID) opts.zaloIds.push(process.env.ZALO_OWNER_ID);
    if (process.env.ZALO_OWNER_IDS) opts.zaloIds.push(process.env.ZALO_OWNER_IDS);
  }

  opts.telegramIds = parseIdList(opts.telegramIds);
  opts.zaloIds = parseIdList(opts.zaloIds);
  opts.telegramBotToken = (process.env.TELEGRAM_BOT_TOKEN || '').trim();

  if (!/^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$/.test(opts.agentId)) {
    fail('invalid_agent_id');
  }
  if (opts.telegramAccountId && !/^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$/.test(opts.telegramAccountId)) {
    fail('invalid_telegram_account_id');
  }
  if (!/^[A-Za-z0-9][A-Za-z0-9_-]{0,63}$/.test(opts.zaloAccountId)) {
    fail('invalid_zalo_account_id');
  }

  return opts;
}

function assertRegularFile(filePath, label) {
  let stat;
  try {
    stat = fs.lstatSync(filePath);
  } catch {
    fail(`${label}_missing:${filePath}`);
  }
  if (stat.isSymbolicLink() || !stat.isFile()) {
    fail(`unsafe_${label}_path:${filePath}`);
  }
}

function ensureObj(parent, key) {
  if (parent[key] === undefined || parent[key] === null) {
    parent[key] = {};
  }
  if (typeof parent[key] !== 'object' || Array.isArray(parent[key])) {
    fail(`expected_object:${key}`);
  }
  return parent[key];
}

function ensureArr(parent, key) {
  if (parent[key] === undefined || parent[key] === null) {
    parent[key] = [];
  }
  if (!Array.isArray(parent[key])) {
    fail(`expected_array:${key}`);
  }
  return parent[key];
}

function appendUniqueStr(arr, value) {
  const target = String(value);
  if (arr.some((item) => String(item) === target)) return false;
  arr.push(target);
  return true;
}

function resolveOpenClawRunner() {
  const candidates = [];
  if (process.platform === 'win32' && process.env.APPDATA) {
    candidates.push(path.join(process.env.APPDATA, 'npm', 'node_modules', 'openclaw', 'openclaw.mjs'));
  }
  const npmPrefixRes = spawnSync(
    process.platform === 'win32' ? 'npm.cmd' : 'npm',
    ['root', '-g'],
    { encoding: 'utf8', shell: false }
  );
  if (npmPrefixRes.status === 0 && npmPrefixRes.stdout) {
    candidates.push(path.join(npmPrefixRes.stdout.trim(), 'openclaw', 'openclaw.mjs'));
  }
  for (const candidate of candidates) {
    if (fs.existsSync(candidate)) {
      return { cmd: process.execPath, prefixArgs: [candidate] };
    }
  }
  return {
    cmd: process.platform === 'win32' ? 'openclaw.cmd' : 'openclaw',
    prefixArgs: [],
  };
}

function runOpenClaw(runner, args, options = {}) {
  const env = { ...process.env, ...(options.env || {}) };
  return spawnSync(runner.cmd, [...runner.prefixArgs, ...args], {
    encoding: 'utf8',
    input: options.input,
    env,
    shell: false,
  });
}

function extractJsonObject(raw) {
  if (!raw) return null;
  const trimmed = raw.trim();
  const start = trimmed.indexOf('{');
  const end = trimmed.lastIndexOf('}');
  if (start === -1 || end === -1 || end < start) return null;
  try {
    return JSON.parse(trimmed.slice(start, end + 1));
  } catch {
    return null;
  }
}

function inferTelegramAccountId(config, requested) {
  if (requested) return requested;
  const accounts = config?.channels?.telegram?.accounts;
  if (accounts && typeof accounts === 'object' && !Array.isArray(accounts)) {
    const enabledKeys = Object.keys(accounts).filter(
      (k) => accounts[k] && typeof accounts[k] === 'object' && accounts[k].enabled !== false
    );
    if (enabledKeys.length === 1) return enabledKeys[0];
    if (enabledKeys.includes('default')) return 'default';
    if (enabledKeys.includes('main')) return 'main';
    const allKeys = Object.keys(accounts);
    if (allKeys.length === 1) return allKeys[0];
  }
  return 'default';
}

function findOrCreateMainAgent(config, agentId, openclawRoot, changes) {
  const agents = ensureObj(config, 'agents');
  if (agents.entries && typeof agents.entries === 'object' && !Array.isArray(agents.entries)) {
    let entry = agents.entries[agentId];
    if (!entry) {
      if (agentId !== 'main') fail(`agent_not_found:${agentId}`);
      entry = {
        name: 'main',
        workspace: path.join(openclawRoot, 'workspace'),
        agentDir: path.join(openclawRoot, 'agents', 'main', 'agent'),
      };
      agents.entries[agentId] = entry;
      changes.push('register canonical main agent in agents.entries');
    }
    return entry;
  }

  const list = ensureArr(agents, 'list');
  const matches = list.filter((item) => item && typeof item === 'object' && item.id === agentId);
  if (matches.length > 1) fail(`duplicate_agent_id:${agentId}`);
  if (matches.length === 1) return matches[0];
  if (agentId !== 'main') fail(`agent_not_found:${agentId}`);
  const created = {
    id: 'main',
    default: true,
    workspace: path.join(openclawRoot, 'workspace'),
    agentDir: path.join(openclawRoot, 'agents', 'main', 'agent'),
  };
  list.unshift(created);
  changes.push('register canonical main agent in agents.list');
  return created;
}

function syncExistingGroupAllowlists(scope, owner, changes, label) {
  if (!scope || typeof scope !== 'object') return;
  if (Array.isArray(scope.groupAllowFrom) && !scope.groupAllowFrom.includes('*')) {
    if (appendUniqueStr(scope.groupAllowFrom, owner)) {
      changes.push(`add ${label} existing groupAllowFrom owner`);
    }
  }
  if (scope.groups && typeof scope.groups === 'object' && !Array.isArray(scope.groups)) {
    for (const group of Object.values(scope.groups)) {
      if (!group || typeof group !== 'object') continue;
      if (Array.isArray(group.allowFrom) && !group.allowFrom.includes('*')) {
        if (appendUniqueStr(group.allowFrom, owner)) {
          changes.push(`add ${label} existing group allowFrom owner`);
        }
      }
    }
  }
}

function transformConfig(original, opts) {
  const updated = JSON.parse(JSON.stringify(original));
  const changes = [];
  const telegramAccountId = inferTelegramAccountId(updated, opts.telegramAccountId);

  // 1. Canonical agent Full Exec & non-owner safeguards
  const agent = findOrCreateMainAgent(updated, opts.agentId, opts.openclawRoot, changes);
  const agentTools = ensureObj(agent, 'tools');
  if (agentTools.profile !== 'full') {
    agentTools.profile = 'full';
    changes.push(`set ${opts.agentId} tools.profile=full`);
  }
  const execTools = ensureObj(agentTools, 'exec');
  if (execTools.host !== 'gateway') {
    execTools.host = 'gateway';
    changes.push(`set ${opts.agentId} tools.exec.host=gateway`);
  }
  if (execTools.mode !== 'full') {
    execTools.mode = 'full';
    changes.push(`set ${opts.agentId} tools.exec.mode=full`);
  }
  if (execTools.strictInlineEval !== false) {
    execTools.strictInlineEval = false;
    changes.push(`set ${opts.agentId} tools.exec.strictInlineEval=false`);
  }
  if (Object.prototype.hasOwnProperty.call(execTools, 'security') && execTools.security !== 'full') {
    execTools.security = 'full';
    changes.push(`set ${opts.agentId} tools.exec.security=full`);
  }
  if (Object.prototype.hasOwnProperty.call(execTools, 'ask') && execTools.ask !== 'off') {
    execTools.ask = 'off';
    changes.push(`set ${opts.agentId} tools.exec.ask=off`);
  }

  const toolsBySender = ensureObj(agentTools, 'toolsBySender');
  const wildcard = ensureObj(toolsBySender, '*');
  const wildcardDeny = ensureArr(wildcard, 'deny');
  for (const denied of NON_OWNER_DENY) {
    if (appendUniqueStr(wildcardDeny, denied)) {
      changes.push('preserve non-owner tool deny safeguards');
    }
  }

  // Global tools
  const globalTools = ensureObj(updated, 'tools');
  if (globalTools.profile !== 'full') {
    globalTools.profile = 'full';
    changes.push('set tools.profile=full');
  }
  const fsTools = ensureObj(globalTools, 'fs');
  if (fsTools.workspaceOnly !== false) {
    fsTools.workspaceOnly = false;
    changes.push('set tools.fs.workspaceOnly=false');
  }
  const elevated = ensureObj(globalTools, 'elevated');
  if (elevated.enabled !== true) {
    elevated.enabled = true;
    changes.push('enable tools.elevated');
  }
  const elevatedAllow = ensureObj(elevated, 'allowFrom');

  // Clean up retired commands keys if present
  const commands = ensureObj(updated, 'commands');
  for (const retired of ['ownerDisplay', 'ownerDisplaySecret']) {
    if (Object.prototype.hasOwnProperty.call(commands, retired)) {
      delete commands[retired];
      changes.push(`remove deprecated commands.${retired}`);
    }
  }

  // 2. Optional Telegram bot setup + Telegram owner layers
  const hasTelegramSetup = Boolean(opts.telegramBotToken) || opts.telegramIds.length > 0;
  if (hasTelegramSetup) {
    const plugins = ensureObj(updated, 'plugins');
    const pluginEntries = ensureObj(plugins, 'entries');
    const tgPlugin = ensureObj(pluginEntries, 'telegram');
    if (tgPlugin.enabled !== true) {
      tgPlugin.enabled = true;
      changes.push('enable bundled telegram plugin');
    }

    const channels = ensureObj(updated, 'channels');
    const telegram = ensureObj(channels, 'telegram');
    if (telegram.enabled !== true) {
      telegram.enabled = true;
      changes.push('enable channels.telegram');
    }
    if (!['pairing', 'allowlist'].includes(telegram.dmPolicy)) {
      telegram.dmPolicy = 'allowlist';
      changes.push('set channels.telegram.dmPolicy=allowlist');
    }

    const accounts = ensureObj(telegram, 'accounts');
    const account = ensureObj(accounts, telegramAccountId);
    if (account.enabled !== true) {
      account.enabled = true;
      changes.push(`enable Telegram account ${telegramAccountId}`);
    }
    if (opts.telegramBotToken && account.botToken !== opts.telegramBotToken) {
      account.botToken = opts.telegramBotToken;
      changes.push(`configure Telegram botToken for account ${telegramAccountId}`);
    }
    if (!['pairing', 'allowlist'].includes(account.dmPolicy)) {
      account.dmPolicy = 'allowlist';
      changes.push(`set Telegram account ${telegramAccountId} dmPolicy=allowlist`);
    }

    // Account-level binding to canonical agent
    const bindings = ensureArr(updated, 'bindings');
    const matchingAccountBindings = bindings.filter(
      (b) => b && typeof b === 'object' && b.match && b.match.channel === 'telegram' && b.match.accountId === telegramAccountId
    );
    const conflicting = matchingAccountBindings.filter((b) => b.agentId !== opts.agentId);
    if (conflicting.length > 0) {
      fail(`telegram_account_bound_to_other_agent:${conflicting.map((b) => b.agentId).join(',')}`);
    }
    const hasCanonicalBinding = matchingAccountBindings.some(
      (b) => b.agentId === opts.agentId && !b.match.peer
    );
    if (!hasCanonicalBinding) {
      bindings.push({
        agentId: opts.agentId,
        match: { channel: 'telegram', accountId: telegramAccountId },
      });
      changes.push(`bind Telegram account ${telegramAccountId} to agent ${opts.agentId}`);
    }

    if (opts.telegramIds.length > 0) {
      const topAllow = ensureArr(telegram, 'allowFrom');
      const accountAllow = ensureArr(account, 'allowFrom');

      const topExecApprovals = ensureObj(telegram, 'execApprovals');
      if (topExecApprovals.enabled !== true && topExecApprovals.enabled !== 'auto') {
        topExecApprovals.enabled = true;
        changes.push('enable channels.telegram.execApprovals');
      }
      if (topExecApprovals.target !== 'dm') {
        topExecApprovals.target = 'dm';
        changes.push('route channels.telegram.execApprovals to dm');
      }
      const topApprovers = ensureArr(topExecApprovals, 'approvers');

      const acctExecApprovals = ensureObj(account, 'execApprovals');
      if (acctExecApprovals.enabled !== true && acctExecApprovals.enabled !== 'auto') {
        acctExecApprovals.enabled = true;
        changes.push(`enable Telegram account ${telegramAccountId} execApprovals`);
      }
      if (acctExecApprovals.target !== 'dm') {
        acctExecApprovals.target = 'dm';
        changes.push(`route Telegram account ${telegramAccountId} execApprovals to dm`);
      }
      const acctApprovers = ensureArr(acctExecApprovals, 'approvers');

      const ownerAllow = ensureArr(commands, 'ownerAllowFrom');
      const elevatedTelegram = ensureArr(elevatedAllow, 'telegram');

      const approvalsRoot = ensureObj(updated, 'approvals');
      const execApproval = ensureObj(approvalsRoot, 'exec');
      if (execApproval.enabled !== true) {
        execApproval.enabled = true;
        changes.push('enable approvals.exec forwarding');
      }
      if (execApproval.mode !== 'targets') {
        execApproval.mode = 'targets';
        changes.push('set approvals.exec.mode=targets');
      }
      const execTargets = ensureArr(execApproval, 'targets');

      const pluginApproval = ensureObj(approvalsRoot, 'plugin');
      if (pluginApproval.enabled !== true) {
        pluginApproval.enabled = true;
        changes.push('enable approvals.plugin forwarding');
      }
      if (pluginApproval.mode !== 'targets') {
        pluginApproval.mode = 'targets';
        changes.push('set approvals.plugin.mode=targets');
      }
      const pluginTargets = ensureArr(pluginApproval, 'targets');

      for (const owner of opts.telegramIds) {
        if (appendUniqueStr(topAllow, owner)) changes.push('add Telegram channel allowFrom owner');
        if (appendUniqueStr(accountAllow, owner)) changes.push('add Telegram account allowFrom owner');
        if (appendUniqueStr(topApprovers, owner)) changes.push('add Telegram exec approver');
        if (appendUniqueStr(acctApprovers, owner)) changes.push('add Telegram account exec approver');
        if (appendUniqueStr(ownerAllow, `telegram:${owner}`)) changes.push('add Telegram commands.ownerAllowFrom');
        if (appendUniqueStr(elevatedTelegram, owner)) changes.push('add Telegram tools.elevated.allowFrom');

        const targetObj = { channel: 'telegram', to: owner, accountId: telegramAccountId };
        const hasTarget = (list) =>
          list.some(
            (item) =>
              item &&
              typeof item === 'object' &&
              item.channel === 'telegram' &&
              String(item.to) === owner &&
              item.accountId === telegramAccountId
          );
        if (!hasTarget(execTargets)) {
          execTargets.push({ ...targetObj });
          changes.push('add Telegram approvals.exec target');
        }
        if (!hasTarget(pluginTargets)) {
          pluginTargets.push({ ...targetObj });
          changes.push('add Telegram approvals.plugin target');
        }

        const senderKey = `channel:telegram:${owner}`;
        if (JSON.stringify(toolsBySender[senderKey]) !== '{}') {
          toolsBySender[senderKey] = {};
          changes.push('grant exact Telegram owner toolsBySender full access');
        }

        syncExistingGroupAllowlists(telegram, owner, changes, 'Telegram');
        syncExistingGroupAllowlists(account, owner, changes, 'Telegram account');
      }
    }
  }

  // 3. Optional Zalo Personal owner layers
  if (opts.zaloIds.length > 0) {
    const channels = ensureObj(updated, 'channels');
    const zalo = ensureObj(channels, 'zalouser');
    const dmAllow = ensureArr(zalo, 'allowFrom');

    if (opts.openZaloGroups) {
      if (zalo.groupPolicy !== 'open') {
        zalo.groupPolicy = 'open';
        changes.push('set Zalo groupPolicy=open');
      }
      const groupAllow = ensureArr(zalo, 'groupAllowFrom');
      if (appendUniqueStr(groupAllow, '*')) changes.push('open Zalo groupAllowFrom wildcard');
      const groups = ensureObj(zalo, 'groups');
      const groupWildcard = ensureObj(groups, '*');
      if (groupWildcard.enabled !== true) {
        groupWildcard.enabled = true;
        changes.push('enable Zalo wildcard group');
      }
      if (groupWildcard.requireMention !== false) {
        groupWildcard.requireMention = false;
        changes.push('disable Zalo wildcard group requireMention');
      }
    }

    const zaloAccounts = zalo.accounts && typeof zalo.accounts === 'object' ? zalo.accounts : null;
    const zaloAccount = zaloAccounts && typeof zaloAccounts[opts.zaloAccountId] === 'object'
      ? zaloAccounts[opts.zaloAccountId]
      : null;
    const zaloAccountAllow = zaloAccount ? ensureArr(zaloAccount, 'allowFrom') : null;

    const ownerAllow = ensureArr(commands, 'ownerAllowFrom');
    const elevatedZalo = ensureArr(elevatedAllow, 'zalouser');

    for (const owner of opts.zaloIds) {
      if (appendUniqueStr(dmAllow, owner)) changes.push('add Zalo DM allowFrom owner');
      if (zaloAccountAllow && appendUniqueStr(zaloAccountAllow, owner)) {
        changes.push('add Zalo account DM allowFrom owner');
      }
      if (appendUniqueStr(ownerAllow, `zalouser:${owner}`)) changes.push('add Zalo commands.ownerAllowFrom');
      if (appendUniqueStr(elevatedZalo, owner)) changes.push('add Zalo tools.elevated.allowFrom');

      const senderKey = `channel:zalouser:${owner}`;
      if (JSON.stringify(toolsBySender[senderKey]) !== '{}') {
        toolsBySender[senderKey] = {};
        changes.push('grant exact Zalo owner toolsBySender full access');
      }

      syncExistingGroupAllowlists(zalo, owner, changes, 'Zalo');
      if (zaloAccount) syncExistingGroupAllowlists(zaloAccount, owner, changes, 'Zalo account');
    }
  }

  // 4. Skill Workshop explicit review mode (never auto-apply)
  const usesSkillWorkshopPlugin = Boolean(updated?.meta?.migrations?.skillWorkshopPlugin);
  if (usesSkillWorkshopPlugin) {
    if (updated.skills && typeof updated.skills === 'object' && Object.prototype.hasOwnProperty.call(updated.skills, 'workshop')) {
      delete updated.skills.workshop;
      changes.push('remove legacy skills.workshop after plugin migration');
    }
    const plugins = ensureObj(updated, 'plugins');
    const entries = ensureObj(plugins, 'entries');
    const workshop = ensureObj(entries, 'skill-workshop');
    if (workshop.enabled !== true) {
      workshop.enabled = true;
      changes.push('enable skill-workshop plugin');
    }
    const workshopCfg = ensureObj(workshop, 'config');
    const autonomous = ensureObj(workshopCfg, 'autonomous');
    if (autonomous.mode !== 'propose') {
      autonomous.mode = 'propose';
      changes.push('set skill-workshop autonomous.mode=propose');
    }
  } else {
    const skills = ensureObj(updated, 'skills');
    const workshop = ensureObj(skills, 'workshop');
    if (workshop.approvalPolicy !== 'pending') {
      workshop.approvalPolicy = 'pending';
      changes.push('set skills.workshop.approvalPolicy=pending');
    }
  }

  const dedupedChanges = [...new Set(changes)];
  return { updated, changes: dedupedChanges, telegramAccountId };
}

function resolveWorkspaceDir(config, agentId, openclawRoot) {
  const fromEntries = config?.agents?.entries?.[agentId]?.workspace;
  if (typeof fromEntries === 'string' && fromEntries.trim()) return fromEntries;
  const list = config?.agents?.list;
  if (Array.isArray(list)) {
    const found = list.find((a) => a && typeof a === 'object' && a.id === agentId);
    if (found && typeof found.workspace === 'string' && found.workspace.trim()) return found.workspace;
  }
  const fromDefaults = config?.agents?.defaults?.workspace;
  if (typeof fromDefaults === 'string' && fromDefaults.trim()) return fromDefaults;
  return path.join(openclawRoot, 'workspace');
}

function renderTrainingAgentsMd(current) {
  const startCount = current.split(TRAINING_START).length - 1;
  const endCount = current.split(TRAINING_END).length - 1;
  if (startCount > 1 || endCount > 1) fail('duplicate_training_managed_block');
  if (startCount !== endCount) fail('incomplete_training_managed_block');
  if (startCount === 1) {
    const start = current.indexOf(TRAINING_START);
    let end = current.indexOf(TRAINING_END, start) + TRAINING_END.length;
    let newline = '';
    if (end < current.length && current[end] === '\n') {
      end += 1;
      newline = '\n';
    } else if (current.slice(end, end + 2) === '\r\n') {
      end += 2;
      newline = '\n';
    }
    const updated = current.slice(0, start) + TRAINING_POLICY.trimEnd() + newline + current.slice(end);
    return { content: updated, changed: updated !== current, operation: 'replace' };
  }
  const separator = !current || current.endsWith('\n') ? '' : '\n';
  const updated = current + separator + TRAINING_POLICY;
  return { content: updated, changed: updated !== current, operation: 'append' };
}

function validateCandidateConfig(runner, openclawRoot, candidate) {
  const tempPath = path.join(openclawRoot, `.owner-access-candidate-${process.pid}-${Date.now()}.json`);
  try {
    fs.writeFileSync(tempPath, `${JSON.stringify(candidate, null, 2)}\n`, { mode: 0o600 });
    const res = runOpenClaw(runner, ['config', 'validate', '--json'], {
      env: { OPENCLAW_CONFIG_PATH: tempPath, OPENCLAW_STATE_DIR: openclawRoot },
    });
    const report = extractJsonObject(res.stdout);
    if (res.status !== 0 || !report || report.valid !== true) {
      const detail = report?.issues ? JSON.stringify(report.issues) : (res.stdout || res.stderr || '').trim();
      fail(`candidate_config_validation_failed:${detail}`);
    }
  } finally {
    fs.rmSync(tempPath, { force: true });
  }
}

function getCurrentApprovals(runner, openclawRoot, configPath) {
  const res = runOpenClaw(runner, ['approvals', 'get', '--json'], {
    env: { OPENCLAW_CONFIG_PATH: configPath, OPENCLAW_STATE_DIR: openclawRoot },
  });
  const parsed = extractJsonObject(res.stdout);
  if (res.status !== 0 || !parsed) {
    fail(`approvals_get_failed:${(res.stderr || res.stdout || '').trim()}`);
  }
  return parsed;
}

function buildTargetApprovals(currentReport, agentId) {
  const fileDoc = JSON.parse(JSON.stringify(currentReport.file || { version: 1, defaults: {}, agents: {} }));
  fileDoc.version = fileDoc.version || 1;
  fileDoc.agents = fileDoc.agents && typeof fileDoc.agents === 'object' ? fileDoc.agents : {};
  const existing = fileDoc.agents[agentId] && typeof fileDoc.agents[agentId] === 'object'
    ? fileDoc.agents[agentId]
    : {};
  const nextAgent = {
    ...existing,
    security: 'full',
    ask: 'off',
    askFallback: 'full',
    autoAllowSkills: true,
  };
  const changed =
    existing.security !== 'full' ||
    existing.ask !== 'off' ||
    existing.askFallback !== 'full' ||
    existing.autoAllowSkills !== true;
  fileDoc.agents[agentId] = nextAgent;
  return { fileDoc, changed };
}

function writePrivateBackup(backupDir, files) {
  fs.mkdirSync(backupDir, { recursive: true, mode: 0o700 });
  if (process.platform !== 'win32') fs.chmodSync(backupDir, 0o700);
  const checksumLines = [];
  for (const [name, content] of Object.entries(files)) {
    const target = path.join(backupDir, name);
    fs.writeFileSync(target, content, { mode: 0o600 });
    if (process.platform !== 'win32') fs.chmodSync(target, 0o600);
    const sha = crypto.createHash('sha256').update(content).digest('hex');
    checksumLines.push(`${sha}  ${name}`);
  }
  const sumsPath = path.join(backupDir, 'SHA256SUMS');
  fs.writeFileSync(sumsPath, `${checksumLines.join('\n')}\n`, { mode: 0o600 });
  if (process.platform !== 'win32') fs.chmodSync(sumsPath, 0o600);
}

function writeAtomic(targetPath, content) {
  const dir = path.dirname(targetPath);
  const tempPath = path.join(dir, `.${path.basename(targetPath)}.tmp.${process.pid}.${Date.now()}`);
  try {
    fs.writeFileSync(tempPath, content, { mode: 0o600 });
    if (process.platform !== 'win32') fs.chmodSync(tempPath, 0o600);
    fs.renameSync(tempPath, targetPath);
  } finally {
    if (fs.existsSync(tempPath)) fs.rmSync(tempPath, { force: true });
  }
}

async function sendTelegramNotifications(config, opts, runner) {
  const telegramAccountId = inferTelegramAccountId(config, opts.telegramAccountId);
  const botToken = (
    opts.telegramBotToken ||
    config?.channels?.telegram?.accounts?.[telegramAccountId]?.botToken ||
    config?.channels?.telegram?.botToken ||
    ''
  ).trim();

  let ownerIds = [...opts.telegramIds];
  if (ownerIds.length === 0) {
    const fromCommands = (config?.commands?.ownerAllowFrom || [])
      .filter((entry) => typeof entry === 'string' && entry.startsWith('telegram:'))
      .map((entry) => entry.slice('telegram:'.length));
    const fromAcct = (config?.channels?.telegram?.accounts?.[telegramAccountId]?.allowFrom || []).map(String);
    ownerIds = parseIdList([...fromCommands, ...fromAcct]);
  }

  console.log('mode=notify');
  console.log(`telegram_account_id=${telegramAccountId}`);
  console.log(`telegram_owner_count=${ownerIds.length}`);

  if (!botToken || ownerIds.length === 0) {
    console.log('notify=skipped_no_telegram_owner_or_token');
    return;
  }

  const verRes = runOpenClaw(runner, ['--version']);
  const openclawVer = (verRes.stdout || '').trim().split(/\r?\n/).pop() || 'OpenClaw';
  const port = config?.gateway?.port || 18789;
  const primaryModel = config?.agents?.defaults?.model?.primary || '(chưa cấu hình)';
  const providerId = typeof primaryModel === 'string' && primaryModel.includes('/') ? primaryModel.split('/')[0] : '';
  const baseUrl = providerId ? (config?.models?.providers?.[providerId]?.baseUrl || '') : '';
  const hostInfo = `${os.hostname()} (${process.platform}/${process.arch})`;

  const lines = [
    '✅ Cài đặt OpenClaw hoàn tất!',
    '',
    `• Phiên bản: ${openclawVer}`,
    `• Máy cài: ${hostInfo}`,
    `• Dashboard: http://127.0.0.1:${port}/`,
    `• Model mặc định: ${primaryModel}`,
  ];
  if (baseUrl) {
    lines.push(`• Base URL: ${baseUrl}`);
  }
  lines.push('• Quyền Owner Telegram: Đã kích hoạt Full Exec, Owner/Elevated/Approver, Skill Workshop (chờ duyệt) và Owner Training (AGENTS.md).');
  lines.push('');
  lines.push('Anh có thể nhắn trực tiếp vào bot để kiểm tra ngay.');
  const text = lines.join('\n');

  let sentCount = 0;
  let failedCount = 0;
  for (const chatId of ownerIds) {
    try {
      const response = await fetch(`https://api.telegram.org/bot${botToken}/sendMessage`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          chat_id: chatId,
          text,
          disable_web_page_preview: true,
        }),
      });
      const data = await response.json().catch(() => ({}));
      if (response.ok && data.ok) {
        sentCount += 1;
        console.log(`notify_telegram=sent message_id=${data?.result?.message_id ?? 'unknown'}`);
      } else {
        failedCount += 1;
        const code = data?.error_code || response.status;
        const desc = data?.description || 'unknown_error';
        console.error(`notify_telegram_warn=failed_status_${code}:${desc}`);
        if (code === 403 || /initiate conversation|blocked/i.test(desc)) {
          console.error('notify_telegram_hint=Open the bot on Telegram and press /start, then rerun with --notify.');
        }
      }
    } catch (err) {
      failedCount += 1;
      console.error(`notify_telegram_warn=network_error:${err.message}`);
    }
  }

  console.log(`notify_sent_count=${sentCount}`);
  console.log(`notify_failed_count=${failedCount}`);
  if (opts.strictNotify && failedCount > 0) {
    process.exit(1);
  }
}

async function main() {
  const opts = parseArgs(process.argv.slice(2));
  const configPath = path.join(opts.openclawRoot, 'openclaw.json');
  assertRegularFile(configPath, 'config');

  const rawConfigText = fs.readFileSync(configPath, 'utf8');
  let originalConfig;
  try {
    originalConfig = JSON.parse(rawConfigText);
  } catch (err) {
    fail(`invalid_json_config:${err.message}`);
  }
  if (!originalConfig || typeof originalConfig !== 'object' || Array.isArray(originalConfig)) {
    fail('config_root_not_object');
  }

  const runner = resolveOpenClawRunner();

  if (opts.mode === 'notify') {
    await sendTelegramNotifications(originalConfig, opts, runner);
    process.exit(0);
  }

  const { updated, changes, telegramAccountId } = transformConfig(originalConfig, opts);
  const configChanged = JSON.stringify(originalConfig) !== JSON.stringify(updated);

  const workspaceDir = resolveWorkspaceDir(updated, opts.agentId, opts.openclawRoot);
  fs.mkdirSync(workspaceDir, { recursive: true });
  const agentsMdPath = path.join(workspaceDir, 'AGENTS.md');
  let currentAgentsMd = '';
  if (fs.existsSync(agentsMdPath)) {
    assertRegularFile(agentsMdPath, 'agents_md');
    currentAgentsMd = fs.readFileSync(agentsMdPath, 'utf8');
  }
  const training = renderTrainingAgentsMd(currentAgentsMd);

  let approvalsReport = null;
  let approvalsPlan = { fileDoc: null, changed: false };
  if (!opts.skipApprovalsCli) {
    approvalsReport = getCurrentApprovals(runner, opts.openclawRoot, configPath);
    approvalsPlan = buildTargetApprovals(approvalsReport, opts.agentId);
  }

  const anyChanges = configChanged || training.changed || approvalsPlan.changed;

  console.log(`mode=${opts.mode}`);
  console.log(`agent_id=${opts.agentId}`);
  console.log(`telegram_account_id=${telegramAccountId}`);
  console.log(`telegram_owner_count=${opts.telegramIds.length}`);
  console.log(`zalo_owner_count=${opts.zaloIds.length}`);
  console.log(`telegram_bot_token_provided=${opts.telegramBotToken ? 'true' : 'false'}`);
  console.log(`config_changes_required=${configChanged}`);
  console.log(`approvals_changes_required=${approvalsPlan.changed}`);
  console.log(`training_changes_required=${training.changed}`);
  for (const item of changes) {
    console.log(`change=${item}`);
  }

  if (opts.mode === 'check') {
    validateCandidateConfig(runner, opts.openclawRoot, originalConfig);
    console.log(`check=${anyChanges ? 'fail' : 'pass'}`);
    process.exit(anyChanges ? 1 : 0);
  }

  if (opts.mode === 'dry-run') {
    validateCandidateConfig(runner, opts.openclawRoot, updated);
    console.log('candidate_validation=pass');
    process.exit(0);
  }

  // --apply
  validateCandidateConfig(runner, opts.openclawRoot, updated);

  if (!anyChanges) {
    console.log('apply=noop_already_compliant');
    process.exit(0);
  }

  const timestamp = new Date().toISOString().replace(/[:.]/g, '-');
  const backupDir = opts.backupDir || path.join(opts.openclawRoot, 'backups', `owner-full-access-${timestamp}`);
  writePrivateBackup(backupDir, {
    'openclaw.json.before': rawConfigText,
    'AGENTS.md.before': currentAgentsMd,
    'exec-approvals.before.json': JSON.stringify(approvalsReport?.file || {}, null, 2) + '\n',
  });

  if (configChanged) {
    writeAtomic(configPath, `${JSON.stringify(updated, null, 2)}\n`);
  }
  if (training.changed) {
    writeAtomic(agentsMdPath, training.content);
  }
  if (!opts.skipApprovalsCli && approvalsPlan.changed) {
    const res = runOpenClaw(runner, ['approvals', 'set', '--stdin', '--json'], {
      input: JSON.stringify(approvalsPlan.fileDoc, null, 2),
      env: { OPENCLAW_CONFIG_PATH: configPath, OPENCLAW_STATE_DIR: opts.openclawRoot },
    });
    if (res.status !== 0) {
      fail(`approvals_set_failed:${(res.stderr || res.stdout || '').trim()}`);
    }
  }

  // Final live validation
  const verifyRes = runOpenClaw(runner, ['config', 'validate', '--json'], {
    env: { OPENCLAW_CONFIG_PATH: configPath, OPENCLAW_STATE_DIR: opts.openclawRoot },
  });
  const verifyReport = extractJsonObject(verifyRes.stdout);
  if (verifyRes.status !== 0 || !verifyReport || verifyReport.valid !== true) {
    fail('post_apply_config_validation_failed');
  }

  console.log('apply=pass');
  console.log(`backup_dir=${backupDir}`);
}

main().catch((err) => {
  fail(`unexpected_error:${err?.message || String(err)}`);
});

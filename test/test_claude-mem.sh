#!/usr/bin/env bash
# test_claude-mem.sh — unit + fuzz tests for lib/claude-mem.sh's pure
# decision functions.

set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/harness.sh"
source "$HERE/../lib/common.sh"   # already_added_error lives here
source "$HERE/../lib/claude-mem.sh"

REAL_PLUGIN_LIST=$'  ❯ claude-mem@thedotmack\n  ❯ ponytail@ponytail'

# --- claude_installed ---------------------------------------------------------
check "claude_installed: real plugin list line"       claude_mem_claude_installed "$REAL_PLUGIN_LIST"
check_fail "claude_installed: list without it"         claude_mem_claude_installed '  ❯ ponytail@ponytail'
check_fail "claude_installed: empty text"              claude_mem_claude_installed ""
# False positive guard: a near-miss plugin id must not count.
check_fail "claude_installed: near-miss id" \
  claude_mem_claude_installed '  ❯ claude-mem-experimental@thedotmack'

# --- codex_installed/runtime_ready (real filesystem checks) -----------------
# Prefix assignment, not a subshell: check/check_fail write to TESTS_RUN/
# TESTS_FAILED in this shell, and a subshell would fork those away silently.
tmp_codex_home="$(mktemp -d)"
HOME="$tmp_codex_home" check_fail "codex_installed: neither plugin cache dir exists" \
  claude_mem_codex_installed
mkdir -p "$tmp_codex_home/.codex/plugins/cache/thedotmack/claude-mem/13.25.3"
printf '{}\n' > "$tmp_codex_home/.codex/plugins/cache/thedotmack/claude-mem/13.25.3/package.json"
HOME="$tmp_codex_home" check "codex_installed: thedotmack cache dir present" \
  claude_mem_codex_installed
check_fail "runtime_ready: missing zod/v3 is not healthy" \
  claude_mem_runtime_ready "$tmp_codex_home/.codex/plugins/cache/thedotmack/claude-mem/13.25.3"
mkdir -p "$tmp_codex_home/.codex/plugins/cache/thedotmack/claude-mem/13.25.3/node_modules/zod/v3"
printf 'export {};\n' > "$tmp_codex_home/.codex/plugins/cache/thedotmack/claude-mem/13.25.3/node_modules/zod/v3/index.js"
check "runtime_ready: zod/v3 dependency present" \
  claude_mem_runtime_ready "$tmp_codex_home/.codex/plugins/cache/thedotmack/claude-mem/13.25.3"
rm -rf "$tmp_codex_home"

tmp_codex_home2="$(mktemp -d)"
mkdir -p "$tmp_codex_home2/.codex/plugins/cache/claude-mem-local/claude-mem/13.25.3"
printf '{}\n' > "$tmp_codex_home2/.codex/plugins/cache/claude-mem-local/claude-mem/13.25.3/package.json"
HOME="$tmp_codex_home2" check "codex_installed: claude-mem-local cache dir present" \
  claude_mem_codex_installed
rm -rf "$tmp_codex_home2"

# --- agy_installed ------------------------------------------------------------
check "agy_installed: top-level claude-mem hook key" \
  claude_mem_agy_installed '{"claude-mem":{"SessionStart":[{"type":"command","command":"node x"}]}}'
check "agy_installed: .claude-mem hook path" \
  claude_mem_agy_installed '{"memory":{"Stop":[{"command":"bun /Users/beau/.claude-mem/hooks/stop.js"}]}}'
check_fail "agy_installed: empty hooks.json" \
  claude_mem_agy_installed '{}'
check_fail "agy_installed: near-miss hook name" \
  claude_mem_agy_installed '{"claude-mem-experimental":{"Stop":[]}}'
check_fail "agy_installed: prose mention without key or path" \
  claude_mem_agy_installed 'note: install claude-mem later'

agy_ensure_fixture() (
  local HOME call_log out
  HOME="$(mktemp -d)"
  trap 'rm -rf "$HOME"' EXIT
  call_log="$HOME/calls"
  run() {
    [ ! -t 0 ] || return 98
    printf '%s\n' "$*" >>"$call_log"
  }
  # Antigravity-only machine (no marketplace scripts yet): non-interactive install.
  claude_mem_ensure_agy >/dev/null
  grep -qx 'npx -y claude-mem install --ide antigravity --provider claude --runtime worker' "$call_log" || return 1
  # Machine with marketplace scripts already installed: direct antigravity-cli wire-up.
  mkdir -p "$HOME/.claude/plugins/marketplaces/thedotmack/plugin/scripts"
  touch "$HOME/.claude/plugins/marketplaces/thedotmack/plugin/scripts/worker-service.cjs" \
        "$HOME/.claude/plugins/marketplaces/thedotmack/plugin/scripts/mcp-server.cjs"
  : >"$call_log"
  claude_mem_ensure_agy >/dev/null
  grep -qx 'npx -y claude-mem antigravity-cli install' "$call_log" || return 1
  # Native Antigravity plugin (v17+) skips even when hooks.json has no claude-mem entry.
  mkdir -p "$HOME/.gemini/config/plugins/claude-mem"
  printf '{"name":"claude-mem"}\n' >"$HOME/.gemini/config/plugins/claude-mem/plugin.json"
  printf '{}\n' >"$HOME/.gemini/config/hooks.json"
  : >"$call_log"
  out="$(claude_mem_ensure_agy)"
  [ ! -s "$call_log" ] && [[ "$out" == *"already installed"* ]] || return 1
  # Legacy hooks.json entry also skips.
  rm -rf "$HOME/.gemini/config/plugins/claude-mem"
  printf '{"claude-mem":{"SessionStart":[]}}\n' >"$HOME/.gemini/config/hooks.json"
  : >"$call_log"
  out="$(claude_mem_ensure_agy)"
  [ ! -s "$call_log" ] && [[ "$out" == *"already installed"* ]]
)
check 'agy ensure: installs non-interactively and skips for native plugin or legacy hooks' agy_ensure_fixture

codex_ensure_fixture() (
  local HOME call_log
  HOME="$(mktemp -d)"
  trap 'rm -rf "$HOME"' EXIT
  call_log="$HOME/calls"
  run() {
    [ ! -t 0 ] || return 98
    printf '%s\n' "$*" >>"$call_log"
  }
  claude_mem_ensure_codex >/dev/null
  grep -qx 'npx -y claude-mem install --ide codex-cli --provider claude --runtime worker' "$call_log"
)
check 'codex ensure: installs non-interactively with explicit runtime' codex_ensure_fixture

worker_agy_fixture() (
  HOME="$(mktemp -d)"
  trap 'rm -rf "$HOME"' EXIT
  mkdir -p "$HOME/.claude-mem/scripts"
  touch "$HOME/.claude-mem/scripts/worker-service.cjs"
  [ "$(claude_mem_worker_script)" = "$HOME/.claude-mem/scripts/worker-service.cjs" ]
)
check 'worker script falls back to ~/.claude-mem runtime for Antigravity-only machines' worker_agy_fixture

# --- already_added_error (shared with ponytail, re-exercised here) ---------
check "already_added_error: real error text" already_added_error \
  "Error: marketplace 'claude-mem' is already added from a different source"
check_fail "already_added_error: unrelated error" already_added_error "Error: network unreachable"

worker_script_fixture() (
  HOME="$(mktemp -d)"
  trap 'rm -rf "$HOME"' EXIT
  root="$HOME/installed memory"
  mkdir -p "$root/scripts" "$HOME/.claude/plugins"
  touch "$root/scripts/worker-service.cjs"
  python3 -c 'import json,sys; json.dump({"plugins":{"claude-mem@thedotmack":[{"installPath":sys.argv[1]}]}},open(sys.argv[2],"w"))' \
    "$root" "$HOME/.claude/plugins/installed_plugins.json"
  [ "$(claude_mem_worker_script)" = "$root/scripts/worker-service.cjs" ]
)
check 'worker script resolves installed Claude registry, including spaces' worker_script_fixture

worker_codex_fixture() (
  HOME="$(mktemp -d)"
  trap 'rm -rf "$HOME"' EXIT
  root="$HOME/.codex/plugins/cache/claude-mem-local/claude-mem/13.28.0"
  mkdir -p "$root/scripts" "$HOME/.claude/plugins"
  printf 'not JSON' > "$HOME/.claude/plugins/installed_plugins.json"
  touch "$root/package.json" "$root/scripts/worker-service.cjs"
  [ "$(claude_mem_worker_script)" = "$root/scripts/worker-service.cjs" ]
)
check 'worker script falls back to Codex runtime after malformed Claude registry' worker_codex_fixture

worker_start_fixture() (
  status="$1" code="$2" expected="$3"
  claude_mem_worker_script() { printf '/fixture/worker-service.cjs\n'; }
  pgrep() { return 1; }
  have() { [ "$1" = bun ]; }
  with_timeout() {
    [ "$1 $2 $3 $4" = '60 bun /fixture/worker-service.cjs start' ] || return 99
    printf '{"status":"%s"}\n' "$status"
    return "$code"
  }
  claude() { return 99; }
  npx() { return 99; }
  nohup() { return 99; }
  claude_mem_start_worker >/dev/null
  [ "$?" = "$expected" ]
)
check 'worker native start waits for ready result without npx or Claude CLI' worker_start_fixture ready 0 0
check 'worker start fails on error JSON even with exit zero' worker_start_fixture error 0 1
check 'worker start fails on native exit error' worker_start_fixture ready 1 1
check 'worker start fails on missing status' worker_start_fixture '' 0 1

worker_existing_fixture() (
  pgrep() { return 0; }
  claude_mem_worker_script() { return 99; }
  with_timeout() { return 99; }
  claude_mem_start_worker >/dev/null
)
check 'existing memory worker stays running without resetting provider backoff' worker_existing_fixture

worker_stop_fixture() (
  running=1 calls=0
  claude_mem_worker_script() { printf '/fixture/worker-service.cjs\n'; }
  have() { [ "$1" = bun ]; }
  pgrep() { [ "$running" = 1 ]; }
  pkill() { return 99; }
  with_timeout() {
    [ "$1 $2 $3 $4" = '60 bun /fixture/worker-service.cjs stop' ] || return 99
    calls=$((calls + 1)); running=0
  }
  claude_mem_stop_worker >/dev/null && [ "$calls" = 1 ] && [ "$running" = 0 ]
)
check 'memory stop uses native clean shutdown rather than broad pkill' worker_stop_fixture

worker_stop_failure_fixture() (
  pgrep() { return 0; }
  claude_mem_worker_script() { printf '/fixture/worker-service.cjs\n'; }
  have() { [ "$1" = bun ]; }
  with_timeout() { return 1; }
  ! claude_mem_stop_worker >/dev/null
)
check 'memory stop propagates native failure' worker_stop_failure_fixture

worker_inspection_failure() (
  pgrep() { return 2; }
  claude_mem_worker_script() { printf '/fixture/worker-service.cjs\n'; }
  claude_mem_worker_cli() { return 99; }
  ! claude_mem_start_worker >/dev/null && ! claude_mem_stop_worker >/dev/null
)
check 'memory lifecycle fails when process inspection is unavailable' worker_inspection_failure

report

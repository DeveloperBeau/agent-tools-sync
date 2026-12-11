#!/usr/bin/env bash
# Shared Markdown plans vault; no Obsidian community plugin or daemon required.

obsidian_enabled() {
  [ "${ATS_OBSIDIAN_PLANS:-0}" = 1 ]
}

setup_obsidian() {
  section "obsidian plans"
  if ! obsidian_enabled; then
    skip "optional integration; set ATS_OBSIDIAN_PLANS=1 to enable setup"
    return 0
  fi
  local agents=() vault
  have claude && agents+=(claude)
  have codex && agents+=(codex)
  have agy && agents+=(agy)
  if [ "${#agents[@]}" -eq 0 ]; then
    skip "Claude Code, Codex, and Antigravity CLI not installed"
    return 0
  fi
  if ! have python3 || ! python3 -c 'import tomllib' >/dev/null 2>&1; then
    warn "shared plans integration needs Python 3.11 or newer; continuing"
    return 0
  fi
  vault="${ATS_PLANS_VAULT:-$HOME/Developer/Personal/plans}"
  if run python3 "$SCRIPT_DIR/lib/plans.py" install --home "$HOME" --vault "$vault" --agents "${agents[@]}"; then
    ok "shared plans vault and agent hooks ready"
  else
    warn "shared plans setup failed; inspect the error before retrying"
  fi
}

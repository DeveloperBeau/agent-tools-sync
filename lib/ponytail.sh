#!/usr/bin/env bash
# ponytail.sh — install/refresh the ponytail plugin in Claude Code, Codex, and
# Antigravity CLI. Claude Code and Codex manage plugins via a marketplace-add +
# install/add pair; re-adding an already-added marketplace errors, so that
# error is tolerated. Antigravity CLI installs directly from the repo URL.

PONYTAIL_REPO="DietrichGebert/ponytail"

# ponytail_claude_installed PLUGIN_LIST_TEXT — 0 if `claude plugin list`
# already shows ponytail@ponytail.
ponytail_claude_installed() {
  printf '%s' "$1" | grep -q 'ponytail@ponytail'
}

# ponytail_codex_installed CONFIG_TOML_TEXT — 0 only if the
# [plugins."ponytail@ponytail"] table exists AND sets enabled = true.
# (Codex's own `plugin list` doesn't reliably print the combined
# name@marketplace id per plugin — config.toml is the source of truth here.)
ponytail_codex_installed() {
  awk '
    /^\[plugins\."ponytail@ponytail"\]/ { insection=1; next }
    /^\[/ { insection=0 }
    insection && /enabled[ \t]*=[ \t]*true/ { found=1 }
    END { exit !found }
  ' <<<"$1"
}

# ponytail_agy_installed PLUGIN_LIST_JSON — 0 if `agy plugin list --json`
# includes an exact "ponytail" plugin entry.
ponytail_agy_installed() {
  printf '%s' "$1" | grep -qE '"(name|id)"[[:space:]]*:[[:space:]]*"ponytail"'
}

ponytail_ensure_claude() {
  local list_text
  list_text="$(claude plugin list 2>/dev/null)"
  if ponytail_claude_installed "$list_text"; then
    if run claude plugin marketplace update ponytail >/dev/null 2>&1 &&
       run claude plugin update ponytail@ponytail >/dev/null 2>&1; then
      ok "Claude Code plugin present, refreshed"
    else
      warn "Claude Code plugin update failed"
    fi
    return
  fi
  local add_out
  add_out="$(claude plugin marketplace add "$PONYTAIL_REPO" 2>&1)"
  if [ $? -ne 0 ] && ! already_added_error "$add_out"; then
    warn "Claude Code marketplace add failed: $add_out"
    return
  fi
  if run claude plugin install ponytail@ponytail; then
    ok "Claude Code plugin installed"
  else
    warn "Claude Code plugin install failed"
  fi
}

ponytail_ensure_codex() {
  local cfg_text
  cfg_text="$(cat "$HOME/.codex/config.toml" 2>/dev/null)"
  if ponytail_codex_installed "$cfg_text"; then
    if run codex plugin marketplace upgrade ponytail >/dev/null 2>&1 &&
       run codex plugin add ponytail@ponytail >/dev/null 2>&1; then
      ok "Codex plugin present, refreshed"
    else
      warn "Codex plugin update failed"
    fi
    return
  fi
  local add_out
  add_out="$(codex plugin marketplace add "$PONYTAIL_REPO" 2>&1)"
  if [ $? -ne 0 ] && ! already_added_error "$add_out"; then
    warn "Codex marketplace add failed: $add_out"
    return
  fi
  if run codex plugin add ponytail@ponytail; then
    ok "Codex plugin installed"
  else
    warn "Codex plugin install failed"
  fi
}

ponytail_ensure_agy() {
  local list_text install_out
  list_text="$(agy plugin list --json 2>/dev/null)"
  if ponytail_agy_installed "$list_text"; then
    if install_out="$(with_timeout 120 agy plugin install "https://github.com/$PONYTAIL_REPO" 2>&1)"; then
      ok "Antigravity CLI plugin present, refreshed"
    elif printf '%s' "$install_out" | grep -qi 'already installed'; then
      skip "Antigravity CLI plugin already installed"
    else
      warn "Antigravity CLI plugin update failed: $install_out"
    fi
    return
  fi
  if run with_timeout 120 agy plugin install "https://github.com/$PONYTAIL_REPO"; then
    ok "Antigravity CLI plugin installed"
  else
    warn "Antigravity CLI plugin install failed"
  fi
}

setup_ponytail() {
  section "ponytail"
  if have claude; then ponytail_ensure_claude; fi
  if have codex; then ponytail_ensure_codex; fi
  if have agy; then ponytail_ensure_agy; fi
}

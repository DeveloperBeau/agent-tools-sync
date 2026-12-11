#!/usr/bin/env bash
# Slipway is private. Keep install/update failures nonfatal for machines without access.

# slipway_developer_dir — the Developer dir of the plain /Applications/Xcode.app.
# `xcode-select` can point at an older, versioned Xcode whose compiler cannot
# read the newer SDK, which fails the Slipway build. A set DEVELOPER_DIR wins.
slipway_developer_dir() {
  [ -z "${DEVELOPER_DIR:-}" ] || { printf '%s\n' "$DEVELOPER_DIR"; return; }
  [ ! -d /Applications/Xcode.app/Contents/Developer ] || printf '%s\n' /Applications/Xcode.app/Contents/Developer
}

# Run a command with `swift build -c release` rewritten to the slipway product.
# The release installer builds every Swift executable, and SlipwayTestHelper is one
# of them. A build that already names a product is left unchanged.
slipway_with_product() {
  local real dir status
  real="$(command -v swift 2>/dev/null || true)"
  if [ -z "$real" ]; then
    "$@"
    return
  fi
  dir="$(mktemp -d "${TMPDIR:-/tmp}/ats-slipway-swift.XXXXXX")" || { "$@"; return; }
  cat >"$dir/swift" <<'EOF'
#!/usr/bin/env bash
set -euo pipefail
if [ "${1-}" = build ] && [ "${2-}" = -c ] && [ "${3-}" = release ]; then
  product=0
  for arg in "$@"; do
    [ "$arg" = --product ] && product=1
  done
  if [ "$product" -eq 0 ]; then
    shift 3
    exec "$SLIPWAY_REAL_SWIFT" build -c release --product slipway "$@"
  fi
fi
exec "$SLIPWAY_REAL_SWIFT" "$@"
EOF
  chmod 755 "$dir/swift"
  local developer_dir
  developer_dir="$(slipway_developer_dir)"
  (
    [ -z "$developer_dir" ] || export DEVELOPER_DIR="$developer_dir"
    SLIPWAY_REAL_SWIFT="$real" PATH="$dir:$PATH" "$@"
  )
  status=$?
  rm -rf "$dir"
  return "$status"
}

slipway_host() {
  if have claude && have codex; then printf 'both\n'
  elif have claude; then printf 'claude\n'
  elif have codex; then printf 'codex\n'
  fi
}

setup_slipway() {
  section "slipway"

  local updater installer host
  local -a host_args=()
  host="$(slipway_host)"
  [ -z "$host" ] || host_args=(--host "$host")

  updater="$(command -v slipway-update 2>/dev/null)"
  if [ -z "$updater" ] && [ -x "$HOME/.local/bin/slipway-update" ]; then
    updater="$HOME/.local/bin/slipway-update"
  fi
  if [ -n "$updater" ]; then
    if slipway_with_product run "$updater" ${host_args[@]+"${host_args[@]}"}; then
      ok "updated"
    else
      warn "update failed; continuing"
    fi
    return 0
  fi

  if ! have gh; then
    skip "not installed; GitHub CLI unavailable"
    return 0
  fi

  installer="$(mktemp)" || { warn "installer download unavailable"; return 0; }
  if ! with_timeout 30 gh api 'repos/DeveloperBeau/Slipway/contents/install.sh?ref=release' \
      -H 'Accept: application/vnd.github.raw+json' >"$installer"; then
    warn "install unavailable; check private repository access"
  elif [ ! -s "$installer" ]; then
    warn "install unavailable; empty bootstrap"
  elif slipway_with_product run bash "$installer" ${host_args[@]+"${host_args[@]}"}; then
    ok "installed"
  else
    warn "install failed; continuing"
  fi
  rm -f "$installer"
  return 0
}

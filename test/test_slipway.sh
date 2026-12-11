#!/usr/bin/env bash
set -u
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$HERE/harness.sh"
source "$HERE/../lib/common.sh"
source "$HERE/../lib/slipway.sh"

slipway_fixture() {
  PATH=/usr/bin:/bin
  export PATH
  HOME="$(mktemp -d)"
  export HOME
  trap 'rm -r "$HOME"' EXIT
  SLIPWAY_TEST_LOG="$HOME/calls"
  export SLIPWAY_TEST_LOG
  cat >"$HOME/installer" <<'INSTALLER'
#!/usr/bin/env bash
printf 'installed %s\n' "$*" >>"$SLIPWAY_TEST_LOG"
INSTALLER
  have() {
    case "$1" in
      gh) [ "${SLIPWAY_HAS_GH:-1}" -eq 1 ] ;;
      claude) [ "${SLIPWAY_HAS_CLAUDE:-0}" -eq 1 ] ;;
      codex) [ "${SLIPWAY_HAS_CODEX:-0}" -eq 1 ] ;;
      *) return 1 ;;
    esac
  }
  with_timeout() {
    [ "${SLIPWAY_FETCH_FAIL:-0}" -eq 0 ] || return 1
    cat "$HOME/installer"
  }
}

slipway_updates_existing() (
  slipway_fixture
  mkdir -p "$HOME/.local/bin"
  cat >"$HOME/.local/bin/slipway-update" <<'UPDATER'
#!/usr/bin/env bash
printf 'updated\n' >>"$SLIPWAY_TEST_LOG"
UPDATER
  chmod +x "$HOME/.local/bin/slipway-update"
  setup_slipway >/dev/null
  [ "$(cat "$SLIPWAY_TEST_LOG")" = updated ]
)
check "Slipway updates existing installation" slipway_updates_existing

slipway_update_failure_nonfatal() (
  slipway_fixture
  mkdir -p "$HOME/.local/bin"
  printf '#!/usr/bin/env bash\nexit 1\n' >"$HOME/.local/bin/slipway-update"
  chmod +x "$HOME/.local/bin/slipway-update"
  setup_slipway >"$HOME/output"
  grep -q 'update failed; continuing' "$HOME/output"
)
check "Slipway update failure does not stop sync" slipway_update_failure_nonfatal

slipway_installs_when_accessible() (
  slipway_fixture
  SLIPWAY_HAS_CLAUDE=1
  setup_slipway >/dev/null
  [ "$(cat "$SLIPWAY_TEST_LOG")" = "installed --host claude" ]
)
check "Slipway installs for installed host when repository accessible" slipway_installs_when_accessible

slipway_host_selection() (
  slipway_fixture
  SLIPWAY_HAS_CLAUDE=1 SLIPWAY_HAS_CODEX=1
  [ "$(slipway_host)" = both ] || return 1
  SLIPWAY_HAS_CLAUDE=1 SLIPWAY_HAS_CODEX=0
  [ "$(slipway_host)" = claude ] || return 1
  SLIPWAY_HAS_CLAUDE=0 SLIPWAY_HAS_CODEX=1
  [ "$(slipway_host)" = codex ] || return 1
  SLIPWAY_HAS_CLAUDE=0 SLIPWAY_HAS_CODEX=0
  [ -z "$(slipway_host)" ]
)
check "Slipway host selection matches installed hosts" slipway_host_selection

slipway_private_failure_nonfatal() (
  slipway_fixture
  SLIPWAY_FETCH_FAIL=1
  setup_slipway >"$HOME/output"
  grep -q 'check private repository access' "$HOME/output"
  [ ! -e "$SLIPWAY_TEST_LOG" ]
)
check "Private repository failure does not stop sync" slipway_private_failure_nonfatal

slipway_without_gh_nonfatal() (
  slipway_fixture
  SLIPWAY_HAS_GH=0
  setup_slipway >"$HOME/output"
  grep -q 'GitHub CLI unavailable' "$HOME/output"
)
check "Slipway skipped without GitHub CLI" slipway_without_gh_nonfatal

slipway_fake_swift() {
  mkdir -p "$HOME/bin"
  cat >"$HOME/bin/swift" <<'EOF'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$SLIPWAY_TEST_LOG"
EOF
  chmod +x "$HOME/bin/swift"
  PATH="$HOME/bin:/usr/bin:/bin"
  export PATH
}

slipway_update_builds_slipway_product() (
  slipway_fixture
  slipway_fake_swift
  mkdir -p "$HOME/.local/bin"
  cat >"$HOME/.local/bin/slipway-update" <<'EOF'
#!/usr/bin/env bash
swift build -c release
EOF
  chmod +x "$HOME/.local/bin/slipway-update"
  setup_slipway >/dev/null
  [ "$(cat "$SLIPWAY_TEST_LOG")" = "build -c release --product slipway" ]
)
check "Slipway update builds the slipway product" slipway_update_builds_slipway_product

slipway_update_keeps_named_product() (
  slipway_fixture
  slipway_fake_swift
  mkdir -p "$HOME/.local/bin"
  cat >"$HOME/.local/bin/slipway-update" <<'EOF'
#!/usr/bin/env bash
swift build -c release --product slipway
EOF
  chmod +x "$HOME/.local/bin/slipway-update"
  setup_slipway >/dev/null
  [ "$(cat "$SLIPWAY_TEST_LOG")" = "build -c release --product slipway" ]
)
check "Slipway update keeps a build that already names a product" slipway_update_keeps_named_product

slipway_install_builds_slipway_product() (
  slipway_fixture
  slipway_fake_swift
  cat >"$HOME/installer" <<'EOF'
#!/usr/bin/env bash
swift build -c release
EOF
  setup_slipway >/dev/null
  [ "$(cat "$SLIPWAY_TEST_LOG")" = "build -c release --product slipway" ]
)
check "Slipway install builds the slipway product" slipway_install_builds_slipway_product

slipway_other_swift_commands_stay() (
  slipway_fixture
  slipway_fake_swift
  slipway_with_product swift test --filter Foo
  [ "$(cat "$SLIPWAY_TEST_LOG")" = "test --filter Foo" ]
)
check "Other swift commands stay unchanged" slipway_other_swift_commands_stay

check "slipway_developer_dir: a set DEVELOPER_DIR wins" bash -c '
  source "$1"; [ "$(DEVELOPER_DIR=/custom slipway_developer_dir)" = /custom ]' bash "$HERE/../lib/slipway.sh"
check "slipway_developer_dir: otherwise the plain Xcode.app" bash -c '
  source "$1"; unset DEVELOPER_DIR
  [ ! -d /Applications/Xcode.app/Contents/Developer ] ||
    [ "$(slipway_developer_dir)" = /Applications/Xcode.app/Contents/Developer ]' bash "$HERE/../lib/slipway.sh"

report

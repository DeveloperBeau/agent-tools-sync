#!/usr/bin/env bash
# Inspect user registries without health checks that launch MCP servers.

mcp_user_config() {
  case "$1" in
    claude)
      if [ -n "${CLAUDE_CONFIG_DIR:-}" ]; then
        printf '%s/.claude.json\n' "$CLAUDE_CONFIG_DIR"
      else
        printf '%s/.claude.json\n' "$HOME"
      fi ;;
    codex) printf '%s/config.toml\n' "${CODEX_HOME:-$HOME/.codex}" ;;
    agy) printf '%s/mcp_config.json\n' "${ANTIGRAVITY_CONFIG_DIR:-$HOME/.gemini/config}" ;;
  esac
}

# Return 0 for an existing name, 1 for missing, 2 for unsafe/unreadable config
# (printing the path and reason on stdout when returning 2).
mcp_registered() {
  python3 - "$1" "$(mcp_user_config "$1")" "$2" <<'PY'
import json, pathlib, sys

agent, filename, name = sys.argv[1:]
path = pathlib.Path(filename)
try:
    text = path.read_text(encoding="utf-8")
except FileNotFoundError:
    if path.is_symlink():
        print(f"{path}: dangling symlink")
        raise SystemExit(2)
    raise SystemExit(1)
except OSError as exc:
    print(f"{path}: {exc.strerror or exc}")
    raise SystemExit(2)
except UnicodeError:
    print(f"{path}: invalid UTF-8")
    raise SystemExit(2)
try:
    if agent == "agy":
        # agy (Go encoding/json) treats empty files, JSON null, and
        # {"mcpServers": null} as an empty MCP registry.
        if not text.strip():
            raise SystemExit(1)
        data = json.loads(text)
        if data is None:
            raise SystemExit(1)
        if not isinstance(data, dict):
            print(f"{path}: root must be a JSON object")
            raise SystemExit(2)
        servers = data.get("mcpServers")
        if servers is None:
            raise SystemExit(1)
        if not isinstance(servers, dict):
            print(f"{path}: mcpServers must be a JSON object")
            raise SystemExit(2)
        raise SystemExit(0 if name in servers else 1)
    if agent == "claude":
        data = json.loads(text)
        key = "mcpServers"
    else:
        import tomllib
        data = tomllib.loads(text)
        key = "mcp_servers"
    if not isinstance(data, dict) or not isinstance(data.get(key, {}), dict):
        print(f"{path}: invalid {key} structure")
        raise SystemExit(2)
    raise SystemExit(0 if name in data.get(key, {}) else 1)
except ImportError:
    print("Codex needs Python 3.11+ for tomllib")
    raise SystemExit(2)
except ValueError as exc:
    kind = "JSON" if agent in ("claude", "agy") else "TOML"
    print(f"{path}: invalid {kind} ({exc})")
    raise SystemExit(2)
PY
}

# Native CLIs own writes and escaping. Existing names, including credentials,
# remain untouched even when they use a different endpoint or runtime.
mcp_ensure() {
  local agent="$1" name="$2" transport="$3" state reason
  shift 3
  have "$agent" || { skip "$agent not installed — no $name MCP registration"; return 0; }
  reason="$(mcp_registered "$agent" "$name")"; state=$?
  case "$state" in
    0) skip "$name MCP already registered with $agent; preserved"; return 0 ;;
    1) ;;
    *)
      if [ -n "$reason" ]; then
        warn "$agent user MCP registry unreadable or invalid ($reason); preserved"
      else
        warn "$agent user MCP registry unreadable or invalid; preserved"
      fi
      return 1 ;;
  esac
  local -a args
  if [ "$agent" = claude ]; then
    args=(claude mcp add --scope user)
    if [ "$transport" = http ]; then
      args+=(--transport http "$name" "$@")
    else
      args+=("$name" -- "$@")
    fi
  elif [ "$agent" = agy ]; then
    args=(agy mcp add --type "$transport")
    if [ "$transport" = http ]; then
      args+=("$name" "$@")
    else
      args+=("$name" -- "$@")
    fi
  else
    args=(codex mcp add "$name")
    if [ "$transport" = http ]; then args+=(--url "$@"); else args+=(-- "$@"); fi
  fi
  if run with_timeout 30 "${args[@]}"; then
    ok "$name MCP registered with $agent"
  else
    warn "$name MCP registration failed for $agent"
    return 1
  fi
}

mcp_setup_available() {
  if ! have claude && ! have codex && ! have agy; then
    skip "no installed agents — MCP setup skipped"
    return 1
  fi
  have python3 || { warn "python3 required for safe MCP registry checks"; return 2; }
}

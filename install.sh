#!/usr/bin/env bash
# Terminal AI installer
#
# Usage:
#   source ./install.sh             Install and enable `ai` in the current shell
#   bash install.sh                 Install for future Bash shells
#   bash install.sh --uninstall     Remove the installed client and ~/.bashrc hook

# -----------------------------------------------------------------------------
# Shell check & sourced-mode entrypoint
# -----------------------------------------------------------------------------
if [ -z "${BASH_VERSION:-}" ]; then
    echo 'Use Bash for this installer.' >&2
    return 1 2>/dev/null || exit 1
fi

# When sourced (`source ./install.sh`), run the installer in a child Bash
# process so `set -euo pipefail`, `umask`, and local variables never leak
# into the user's interactive shell.
if [[ ${BASH_SOURCE[0]} != "$0" ]]; then
    if [[ ${1:-} == --uninstall && $# -eq 1 ]]; then
        command bash -- "${BASH_SOURCE[0]}" --uninstall
        return $?
    fi

    if [[ $# -gt 0 ]]; then
        command bash -- "${BASH_SOURCE[0]}" "$@"
        return $?
    fi

    if alias ai &>/dev/null; then
        echo 'An alias named ai already exists. Rename it first or use another shell.' >&2
        return 1
    fi

    command bash -- "${BASH_SOURCE[0]}" --activate || return 1
    source "$HOME/.local/share/terminal-ai/ai.bash" || return 1
    echo 'Ready. Try: ai "What does pwd do?"'
    return 0
fi

# -----------------------------------------------------------------------------
# Strict mode & configuration
# -----------------------------------------------------------------------------
set -euo pipefail
umask 077
: "${HOME:?HOME is unset}"

readonly INSTALL_DIR="$HOME/.local/share/terminal-ai"
readonly CLIENT_FILE="$INSTALL_DIR/ai.bash"
readonly BASHRC_FILE="$HOME/.bashrc"
readonly BASHRC_HOOK='if [ -r "$HOME/.local/share/terminal-ai/ai.bash" ]; then . "$HOME/.local/share/terminal-ai/ai.bash"; fi'
readonly FILE_SIGNATURE='# Managed by terminal-ai (OVHcloud Bash client)'

TEMP_FILE=""

# -----------------------------------------------------------------------------
# Helper functions
# -----------------------------------------------------------------------------
die() {
    echo "$1" >&2
    exit "${2:-1}"
}

cleanup() {
    if [[ -n "$TEMP_FILE" ]]; then
        rm -f -- "$TEMP_FILE"
    fi
}
trap cleanup EXIT

require_python() {
    if ! command -v python3 >/dev/null 2>&1; then
        die 'Python 3 is required. It was not found on PATH.'
    fi
}

validate_paths() {
    # Never overwrite a symlink, directory, or file we do not own.
    if [[ -L "$CLIENT_FILE" || ( -e "$CLIENT_FILE" && ! -f "$CLIENT_FILE" ) ]]; then
        die "Refusing to replace an unrelated file at $CLIENT_FILE"
    fi
    if [[ -f "$CLIENT_FILE" ]] && [[ $(head -n 1 -- "$CLIENT_FILE") != "$FILE_SIGNATURE" ]]; then
        die "Refusing to replace an unrelated file at $CLIENT_FILE"
    fi

    # Allow ~/.bashrc to be absent, a regular file, or a symlink to a regular file.
    if [[ ( -e "$BASHRC_FILE" || -L "$BASHRC_FILE" ) && ! -f "$BASHRC_FILE" ]]; then
        die "Expected a regular file at $BASHRC_FILE"
    fi
}

# -----------------------------------------------------------------------------
# ~/.bashrc hook management
# -----------------------------------------------------------------------------
add_bashrc_hook() {
    if [[ -f "$BASHRC_FILE" ]] && grep -Fqx -- "$BASHRC_HOOK" "$BASHRC_FILE"; then
        return 0
    fi

    # Ensure the hook starts on a new line if ~/.bashrc does not end with one.
    if [[ -s "$BASHRC_FILE" && -n $(tail -c 1 -- "$BASHRC_FILE") ]]; then
        printf '\n' >> "$BASHRC_FILE"
    fi
    printf '%s\n' "$BASHRC_HOOK" >> "$BASHRC_FILE"
}

remove_bashrc_hook() {
    if [[ ! -f "$BASHRC_FILE" ]] || ! grep -Fqx -- "$BASHRC_HOOK" "$BASHRC_FILE"; then
        return 0
    fi

    require_python
    # Rewrite in place so file permissions and symlinks on ~/.bashrc are preserved.
    command python3 -I - "$BASHRC_FILE" "$BASHRC_HOOK" <<'REMOVE_HOOK'
import sys
from pathlib import Path

bashrc_path = Path(sys.argv[1])
hook_line = sys.argv[2].encode() + b"\n"

original = bashrc_path.read_bytes()
updated = b"".join(
    line for line in original.splitlines(keepends=True) if line != hook_line
)

with bashrc_path.open("r+b") as file:
    file.write(updated)
    file.truncate()
REMOVE_HOOK
}

# -----------------------------------------------------------------------------
# Client script generation
# -----------------------------------------------------------------------------
write_client_script() {
    mkdir -p -- "$INSTALL_DIR"
    TEMP_FILE=$(mktemp "$INSTALL_DIR/.ai.XXXXXXXX")

    printf '%s\n' "$FILE_SIGNATURE" > "$TEMP_FILE"
    cat >> "$TEMP_FILE" <<'AI_BASH'
function ai {
    command python3 -I - "$*" <<'PY'
import http.client
import json
import sys
import urllib.error
import urllib.request

API_URL = "https://oai.endpoints.kepler.ai.cloud.ovh.net/v1/chat/completions"
MODEL_NAME = "Qwen3.8-27B"
TIMEOUT_SECONDS = 90


def sanitize_output(text: str) -> str:
    """Keep printable characters, newlines, and tabs; strip terminal control sequences."""
    return "".join(ch for ch in text.strip() if ch in "\n\t" or ch.isprintable())


def ask(question: str) -> str:
    payload = {
        "model": MODEL_NAME,
        "messages": [{"role": "user", "content": question}],
    }
    request = urllib.request.Request(
        API_URL,
        data=json.dumps(payload).encode("utf-8"),
        headers={"Content-Type": "application/json"},
    )

    try:
        with urllib.request.urlopen(request, timeout=TIMEOUT_SECONDS) as response:
            data = json.load(response)
            message = data["choices"][0]["message"]["content"]
    except urllib.error.HTTPError as error:
        if error.code == 429:
            sys.exit("Rate limit reached. Try again in a minute.")
        sys.exit(f"OVHcloud returned HTTP {error.code}. {error.reason}")
    except (OSError, http.client.HTTPException) as error:
        sys.exit(f"Could not reach OVHcloud. {error}")
    except (ValueError, KeyError, IndexError, TypeError):
        sys.exit("The service returned an unexpected response. Try again later.")

    if not isinstance(message, str) or not message.strip():
        sys.exit("The model returned an empty answer. Try again later.")

    return sanitize_output(message)


def main() -> None:
    question = sys.argv[1].strip() if len(sys.argv) > 1 else ""
    if not question or question in ("-h", "--help"):
        print('Usage: ai "your question"')
        print("Each question goes to OVHcloud. Keep secrets out of prompts.")
        sys.exit(0 if question else 2)

    print(ask(question))


if __name__ == "__main__":
    main()
PY
}
AI_BASH

    # Verify syntax before replacing the live client file.
    bash -n "$TEMP_FILE"
    mv -f -- "$TEMP_FILE" "$CLIENT_FILE"
    TEMP_FILE=""
}

# -----------------------------------------------------------------------------
# Commands
# -----------------------------------------------------------------------------
install_client() {
    local mode="${1:-}"

    require_python
    write_client_script
    add_bashrc_hook

    if [[ "$mode" != --activate ]]; then
        echo 'Installed. Open a new Bash terminal, or run this command now:'
        echo 'source "$HOME/.local/share/terminal-ai/ai.bash"'
    fi
}

uninstall_client() {
    remove_bashrc_hook

    if [[ -f "$CLIENT_FILE" ]]; then
        rm -f -- "$CLIENT_FILE"
        rmdir -- "$INSTALL_DIR" 2>/dev/null || true
    fi

    echo 'Removed terminal-ai. Open a fresh Bash terminal to finish.'
}

main() {
    local mode="${1:-}"

    if [[ $# -gt 1 || ( -n "$mode" && "$mode" != --activate && "$mode" != --uninstall ) ]]; then
        die 'Run "source ./install.sh" to install, or "bash install.sh --uninstall" to remove.' 2
    fi

    validate_paths

    if [[ "$mode" == --uninstall ]]; then
        uninstall_client
    else
        install_client "$mode"
    fi
}

main "$@"

#!/usr/bin/env bash
# Install tk: symlink bin/tk onto your PATH and (optionally) enable completion.
#   ./install.sh [--bin DIR] [--completion]
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN="$HOME/.local/bin"; COMP=0
while [ $# -gt 0 ]; do
  case "$1" in
    --bin) BIN="$2"; shift 2 ;;
    --completion) COMP=1; shift ;;
    *) echo "usage: ./install.sh [--bin DIR] [--completion]" >&2; exit 1 ;;
  esac
done
chmod +x "$ROOT/bin/tk" "$ROOT"/tools/*.sh 2>/dev/null || true
mkdir -p "$BIN"
ln -sf "$ROOT/bin/tk" "$BIN/tk"
echo "✓ linked $BIN/tk → $ROOT/bin/tk"
"$ROOT/bin/tk" init >/dev/null
if [ "$COMP" = 1 ]; then
  rc="$HOME/.bashrc"
  grep -q 'tk completion' "$rc" 2>/dev/null || printf '\n# tk completion\ncommand -v tk >/dev/null && eval "$(tk completion)"\n' >>"$rc"
  echo "✓ completion added to $rc"
fi
case ":$PATH:" in *":$BIN:"*) ;; *) echo "! add $BIN to your PATH:  export PATH=\"$BIN:\$PATH\"" ;; esac
echo "Next: tk init --examples && tk list"

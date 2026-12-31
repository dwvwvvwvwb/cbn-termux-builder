#!/usr/bin/env bash
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

PY=""
for c in python3 python; do
    if command -v "$c" >/dev/null 2>&1; then PY="$c"; break; fi
done

if [ -z "$PY" ]; then
    echo "Python is missing. It is needed by the i18n tooling (and by the build);" >&2
    echo "run ./cbn.sh setup to install it. Or install it with:" >&2
    echo "  pkg install python" >&2
    exit 1
fi

exec "$PY" "$SCRIPT_DIR/i18n.py" "$@"

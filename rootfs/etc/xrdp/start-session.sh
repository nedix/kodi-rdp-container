#!/usr/bin/env sh

ENVIRONMENT_FILE="$(mktemp)"

trap 'rm -f "$ENVIRONMENT_FILE"' 0

/command/s6-envdir /run/s6/container_environment /usr/bin/env > "$ENVIRONMENT_FILE"

while IFS= read -r ENV_VAR; do
    ENV_KEY="${ENV_VAR%%=*}"
    eval "CURRENT_VALUE=\${${ENV_KEY}-}"
    if [ -z "$CURRENT_VALUE" ]; then
        export "$ENV_VAR"
    fi
done < "$ENVIRONMENT_FILE"

exec /usr/bin/kodi --windowing=x11

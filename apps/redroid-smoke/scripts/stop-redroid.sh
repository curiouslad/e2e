#!/bin/sh
# Disconnects adb from the redroid container start-redroid.sh started, and removes it.
set -u
NAME=${REDROID_NAME:-e2e-redroid}
PORT=${REDROID_PORT:-5555}
adb disconnect "localhost:$PORT" >/dev/null 2>&1 || true
docker rm -f "$NAME" >/dev/null 2>&1 || true

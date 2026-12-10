#!/bin/sh
# Starts a redroid container (Android in Docker), waits for Android to finish
# booting, and connects adb to it, so `agent-device devices` lists it and the
# e2e mobile engine can drive it. Prints the adb serial on the last line.
#
# Every setting has a default and an environment variable:
#   REDROID_IMAGE    redroid/redroid:15.0.0-latest
#   REDROID_NAME     e2e-redroid       (the container name)
#   REDROID_PORT     5555              (the host port adb connects to)
#   REDROID_WIDTH    1080
#   REDROID_HEIGHT   2400
#   REDROID_DPI      420
#   REDROID_GPU_MODE auto              (host with a GPU in /dev/dri, else guest: software rendering)
#   REDROID_TIMEOUT  240               (seconds to wait for the boot)
#
# The host kernel needs binder. The script loads the binder_linux module when
# the kernel has no binder yet, which needs root (it uses sudo when it is not
# root). Android 16 images also need /dev/ashmem, which current kernels no
# longer ship, so the default image is Android 15.
set -eu

IMAGE=${REDROID_IMAGE:-redroid/redroid:15.0.0-latest}
NAME=${REDROID_NAME:-e2e-redroid}
PORT=${REDROID_PORT:-5555}
WIDTH=${REDROID_WIDTH:-1080}
HEIGHT=${REDROID_HEIGHT:-2400}
DPI=${REDROID_DPI:-420}
GPU_MODE=${REDROID_GPU_MODE:-auto}
TIMEOUT=${REDROID_TIMEOUT:-240}
SERIAL="localhost:$PORT"

say() { printf 'redroid: %s\n' "$*" >&2; }
# adb can block forever on a device that is still coming up, so every call is bounded.
adb_t() { timeout 15 adb "$@"; }
fail() { say "$*"; exit 1; }

as_root() {
  if [ "$(id -u)" = 0 ]; then "$@"; else sudo -n "$@"; fi
}

if ! command -v adb >/dev/null 2>&1; then
  for sdk in "${ANDROID_HOME:-}" "${ANDROID_SDK_ROOT:-}"; do
    if [ -n "$sdk" ] && [ -x "$sdk/platform-tools/adb" ]; then PATH="$sdk/platform-tools:$PATH"; export PATH; break; fi
  done
fi
command -v docker >/dev/null 2>&1 || fail 'docker is not on PATH.'
command -v adb >/dev/null 2>&1 || fail 'adb is not on PATH. Install Android platform-tools, or set ANDROID_HOME.'

# Binder: built into the kernel (binderfs or /dev/binder), or the binder_linux module.
has_binder() { grep -qw binder /proc/filesystems 2>/dev/null || [ -e /dev/binder ]; }
if ! has_binder; then
  say 'the kernel has no binder yet; loading binder_linux'
  as_root modprobe binder_linux devices=binder,hwbinder,vndbinder 2>/dev/null || {
    # Ubuntu ships the module in linux-modules-extra.
    if command -v apt-get >/dev/null 2>&1; then
      as_root apt-get install -y -qq "linux-modules-extra-$(uname -r)" >/dev/null 2>&1 || true
      as_root modprobe binder_linux devices=binder,hwbinder,vndbinder 2>/dev/null || true
    fi
  }
  has_binder || fail "kernel $(uname -r) has no binder, and the binder_linux module could not be loaded. Use a host whose kernel has CONFIG_ANDROID_BINDER_IPC (or the Rust binder) built in or as a module."
fi

adb_t disconnect "$SERIAL" >/dev/null 2>&1 || true
docker rm -f "$NAME" >/dev/null 2>&1 || true

say "starting $IMAGE as $NAME on port $PORT"
# gpu_mode=auto renders on the host's GPU when it has one and in software
# otherwise (a CI runner has none, and host mode crash-loops surfaceflinger
# there); use_memfd replaces /dev/ashmem, which current kernels no longer have.
docker run -d --privileged --name "$NAME" -p "$PORT:5555" "$IMAGE" \
  androidboot.redroid_width="$WIDTH" \
  androidboot.redroid_height="$HEIGHT" \
  androidboot.redroid_dpi="$DPI" \
  androidboot.redroid_gpu_mode="$GPU_MODE" \
  androidboot.use_memfd=true >/dev/null

start=$(date +%s)
while :; do
  if ! docker ps -q --filter "name=^${NAME}\$" | grep -q .; then
    docker logs --tail 40 "$NAME" >&2 2>&1 || true
    fail "container $NAME exited during boot."
  fi
  # Read the boot flag inside the container: adb can list the device long
  # before its shell answers.
  booted=$(timeout 10 docker exec "$NAME" getprop sys.boot_completed 2>/dev/null | tr -d '\r' || true)
  [ "$booted" = 1 ] && break
  elapsed=$(( $(date +%s) - start ))
  if [ "$elapsed" -ge "$TIMEOUT" ]; then
    say "host kernel: $(uname -r)"
    say "binder on the host:"; { grep -w binder /proc/filesystems; ls -l /dev/binder* /dev/binderfs 2>&1; } >&2 || true
    say "binder and ashmem in dmesg:"; as_root dmesg 2>/dev/null | grep -iE 'binder|ashmem|memfd' | tail -20 >&2 || true
    say "container log:"; docker logs --tail 40 "$NAME" >&2 2>&1 || true
    say "boot properties:"; timeout 10 docker exec "$NAME" sh -c 'getprop | grep -E "boot|init.svc" | head -60' >&2 2>&1 || true
    say "crash log:"; timeout 20 docker exec "$NAME" logcat -d -b crash 2>/dev/null | tail -40 >&2 || true
    say "logcat (errors, netd's iptables noise left out):"; timeout 20 docker exec "$NAME" logcat -d '*:E' 2>/dev/null | grep -v IptablesRestoreController | tail -60 >&2 || true
    fail "Android did not finish booting within ${TIMEOUT}s."
  fi
  [ $(( elapsed % 30 )) -lt 3 ] && say "waiting for boot (${elapsed}s, sys.boot_completed='${booted}')"
  sleep 2
done

# Android is up: connect adb, which agent-device drives the device through.
i=0
until [ "$(adb_t -s "$SERIAL" get-state 2>/dev/null)" = device ]; do
  adb_t connect "$SERIAL" >/dev/null 2>&1 || true
  i=$((i + 1)); [ "$i" -ge 15 ] && fail "adb could not connect to $SERIAL."
  sleep 2
done

# The launcher can take a moment after boot_completed; wake and unlock the screen.
adb_t -s "$SERIAL" shell input keyevent KEYCODE_WAKEUP >/dev/null 2>&1 || true
adb_t -s "$SERIAL" shell wm dismiss-keyguard >/dev/null 2>&1 || true
say "booted in $(( $(date +%s) - start ))s"
printf '%s\n' "$SERIAL"

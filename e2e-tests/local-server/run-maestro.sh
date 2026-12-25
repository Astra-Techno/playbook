#!/usr/bin/env bash
# Installs both APKs on the running emulator and runs every Maestro flow, one
# flow per `maestro test` call so a single crash cannot fail the rest.
# Before each flow it waits for Android to be healthy; a flow that failed
# because the device itself died is retried once. On failure it prints the
# texts and ids on screen, since CI artifacts are not always reachable.
# Writes JUnit reports to maestro-output/, prints a summary, and exits
# non-zero if any flow failed.
set -u
out=maestro-output
mkdir -p "$out"
status=0

device_ready() {
  adb wait-for-device
  for _ in $(seq 1 60); do
    if [ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ] &&
       adb shell service check activity 2>/dev/null | grep -q ': found' &&
       adb shell service check package 2>/dev/null | grep -q ': found'; then
      return 0
    fi
    sleep 3
  done
  echo "::warning::device not ready after 180s"
  return 1
}

# The emulator defaults to California, where the seeded venues are not
# "nearby", so Explore would show "No venues found". Put it in Chennai.
set_location() { adb emu geo fix 80.2209 13.0500 >/dev/null 2>&1 || true; }

screen_dump() {
  adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 &&
    adb exec-out cat /sdcard/ui.xml 2>/dev/null |
      grep -oE '(text|content-desc|resource-id)="[^"]+"' | sort -u | head -60
}

summary=()
prev=""
for app in player owner; do
  device_ready
  # Close the app tested before this one. If it froze, Android's
  # "isn't responding" box would stay on top of the next app and fail its
  # first flows too; removing the app takes the box away with it.
  if [ -n "$prev" ]; then
    adb shell am force-stop "com.kocourt.$prev" >/dev/null 2>&1 || true
    adb uninstall "com.kocourt.$prev" >/dev/null 2>&1 || true
    adb shell input keyevent KEYCODE_HOME >/dev/null 2>&1 || true
  fi
  prev=$app
  adb install -r "kocourt-$app.apk" || { echo "::error::could not install kocourt-$app.apk"; status=1; continue; }
  pass=0; fail=0; failed=()
  for flow in maestro/$app/[0-9]*.yaml; do
    name=$(basename "$flow" .yaml)
    for attempt in 1 2; do
      device_ready
      set_location
      log="$out/$app/$name.log"
      mkdir -p "$out/$app"
      maestro test --format junit --output "$out/$app/$name.xml" \
        --debug-output "$out/$app/$name" "$flow" > "$log" 2>&1
      code=$?
      if [ $code -ne 0 ] && [ $attempt -eq 1 ] &&
         grep -qE "DeviceServerDied|Can't find service|UNAVAILABLE|Broken pipe|Failure calling service|AndroidOperationFailed|\] [0-9-]+[a-z-]+ \([0-9]+ms\)" "$log" "$out/$app/$name"/maestro.log 2>/dev/null; then
        echo "::warning::$app/$name: device crashed, retrying once"
        continue
      fi
      break
    done
    if [ $code -eq 0 ]; then
      pass=$((pass+1)); echo "[Passed] $app/$name"
    else
      fail=$((fail+1)); failed+=("$name"); status=1
      echo "[Failed] $app/$name"
      echo "::group::$app/$name details"
      grep -vE '^\s*$|JAVA_TOOL_OPTIONS|_JAVA_OPTIONS' "$log" | tail -25
      echo "--- on screen:"
      screen_dump
      echo "::endgroup::"
    fi
  done
  summary+=("- **$app**: $((pass+fail)) flows, $fail failed")
  for n in "${failed[@]}"; do summary+=("  - failed: $n"); done
done
{
  echo "## Maestro results"
  printf '%s\n' "${summary[@]}"
} | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
exit $status

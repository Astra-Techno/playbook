#!/usr/bin/env bash
# Installs both APKs on the running emulator and runs every Maestro flow.
# Writes JUnit reports and screenshots to maestro-output/, prints a summary,
# and exits non-zero if any flow failed.
set -u
out=maestro-output
mkdir -p "$out"
status=0
for app in player owner; do
  adb install -r "kocourt-$app.apk" || { echo "::error::could not install kocourt-$app.apk"; status=1; continue; }
  maestro test \
    --format junit --output "$out/$app-report.xml" \
    --debug-output "$out/$app" \
    "maestro/$app/" > "$out/$app.log" 2>&1
  code=$?
  cat "$out/$app.log"
  [ $code -ne 0 ] && status=1
  # Artifacts can be hard to reach, so print per-step status of each flow
  # (debug-output writes commands-(<flow>).json) straight into the log.
  echo "::group::$app step details"
  find "$out/$app" -name 'commands-*.json' 2>/dev/null | sort | while read -r f; do
    echo "--- $(basename "$f")"
    jq -r '.[] | "\(.metadata.status // "?")\t\(.command | to_entries[0] | .key + " " + ((.value.description // .value.selector.textRegex // .value.selector.idRegex // "") | tostring))\t\(.metadata.error.message // "")"' "$f" 2>/dev/null \
      | grep -v '^COMPLETED' || true
  done
  find "$out/$app" -name 'maestro.log' 2>/dev/null | head -1 | xargs -r grep -E 'ERROR|Exception' | tail -40
  echo "::endgroup::"
done
{
  echo "## Maestro results"
  for app in player owner; do
    f="$out/$app-report.xml"
    if [ -f "$f" ]; then
      tests=$(grep -o 'tests="[0-9]*"' "$f" | head -1 | grep -o '[0-9]*')
      fails=$(grep -o 'failures="[0-9]*"' "$f" | head -1 | grep -o '[0-9]*')
      echo "- **$app**: ${tests:-?} flows, ${fails:-?} failed"
      grep -o '<testcase[^>]*name="[^"]*"[^/]*>[[:space:]]*<failure' "$f" | grep -o 'name="[^"]*"' | sed 's/^/  - failed: /'
    else
      echo "- **$app**: no report (see $app.log)"
    fi
  done
} | tee -a "${GITHUB_STEP_SUMMARY:-/dev/null}"
exit $status

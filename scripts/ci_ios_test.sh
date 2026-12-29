#!/bin/bash
set -euo pipefail
: "${RUNNER_TEMP:?Set RUNNER_TEMP to the directory containing ios-tests.tar.gz}"
lane=${1:?Choose unit or a WebKit suite}
browser_suites=(RSISecurityWebViewTests WBCCUCheckoutScriptTests EventRewardsTests)
filters=()
for suite in "${browser_suites[@]}"; do
  if [[ "$lane" == unit ]]; then
    filters+=("-skip-testing:Hanger ExpressTests/$suite")
  elif [[ "$lane" == "$suite" ]]; then
    filters+=("-only-testing:Hanger ExpressTests/$suite")
  fi
done
[[ ${#filters[@]} -gt 0 ]] || { echo "Unknown test suite"; exit 1; }

work=$(mktemp -d "$RUNNER_TEMP/hangar-test.XXXXXX")
cd "$work"
tar -xzf "$RUNNER_TEMP/ios-tests.tar.gz"
runs=(*.xctestrun)
[[ ${#runs[@]} == 1 && -f "${runs[0]}" ]]

# Boot before starting any timed fixtures. Avoid additional simulator clones
# and keep each WebKit suite in its own test host.
runtime=${IOS_RUNTIME:-com.apple.CoreSimulator.SimRuntime.iOS-27-0}
device=$(xcrun simctl create "Hangar-$lane" com.apple.CoreSimulator.SimDeviceType.iPhone-17 "$runtime")
trap 'xcrun simctl delete "$device" || true' EXIT
xcrun simctl bootstatus "$device" -b
results="$RUNNER_TEMP/$lane.xcresult"
xcodebuild test-without-building \
  -xctestrun "${runs[0]}" \
  -destination "platform=iOS Simulator,id=$device" \
  -resultBundlePath "$results" \
  -parallel-testing-enabled NO \
  "${filters[@]}" 2>&1 | tee "$RUNNER_TEMP/$lane.log"

# A misspelled filter can otherwise produce a successful zero-test run.
xcrun xcresulttool get test-results summary --path "$results" |
  python3 -c 'import json,sys
summary = json.load(sys.stdin)
print("Passed", summary["passedTests"], "Skipped", summary["skippedTests"])
if summary["passedTests"] == 0:
    sys.exit("No tests passed in this job")'

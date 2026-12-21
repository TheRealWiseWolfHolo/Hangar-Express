#!/bin/bash
# Produce one unsigned, relocatable Debug test bundle for all simulator jobs.
set -euo pipefail
: "${RUNNER_TEMP:?Set RUNNER_TEMP to a fresh build directory}"

xcodebuild build-for-testing \
  -project 'Hanger Express.xcodeproj' \
  -scheme 'Hanger Express Unit Tests' \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath "$RUNNER_TEMP/hangar-derived" \
  ARCHS=arm64 CODE_SIGNING_ALLOWED=NO \
  REMOTE_PRIMARY_BASE_URL= REMOTE_FALLBACK_BASE_URL= \
  REMOTE_TRANSLATION_BASE_URL= REMOTE_IP_REGION_URL= \
  REMOTE_REFERRAL_REWARDS_BASE_URL= SUPPORT_EMAIL_ADDRESS=

cd "$RUNNER_TEMP/hangar-derived/Build/Products"
app='Debug-iphonesimulator/Hangar Express.app'
for key in RemotePrimaryBaseURL RemoteFallbackBaseURL RemoteTranslationBaseURL \
           RemoteIPRegionURL RemoteReferralRewardsBaseURL SupportEmailAddress; do
  value=$(plutil -extract "$key" raw -o - "$app/Info.plist")
  if [[ -n "$value" ]]; then
    echo "::error::Refusing to upload a build with $key configured."
    exit 1
  fi
done
runs=(*.xctestrun)
[[ ${#runs[@]} == 1 && -f "${runs[0]}" ]]
tar -czf "$RUNNER_TEMP/ios-tests.tar.gz" "$app" "${runs[0]}"

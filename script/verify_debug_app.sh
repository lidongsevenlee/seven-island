#!/usr/bin/env bash
set -euo pipefail

APP_BUNDLE="${1:?Pass the path to the Debug app bundle}"
CONTENTS="$APP_BUNDLE/Contents"
MODULE="$CONTENTS/MacOS/Seven Island.debug.dylib"
HELPER="$CONTENTS/XPCServices/BoringNotchXPCHelper.xpc"
BUNDLE_ID=com.local.seven-island

if [[ ! -f "$MODULE" || ! -x "$CONTENTS/MacOS/Seven Island" ||
      "$(/usr/bin/plutil -extract CFBundleIdentifier raw "$CONTENTS/Info.plist")" != "$BUNDLE_ID" ||
      "$(/usr/bin/plutil -extract CFBundleDisplayName raw "$CONTENTS/Info.plist")" != 'Seven Island Debug' ]]; then
  echo "Expected the Seven Island Debug build at $APP_BUNDLE" >&2
  exit 1
fi

codesign --verify --deep --strict "$APP_BUNDLE"
team=$(codesign --display --verbose=4 "$APP_BUNDLE" 2>&1 | sed -n 's/^TeamIdentifier=//p')
if [[ ! "$team" =~ ^[A-Z0-9]{10}$ ]]; then
  echo "A stable signing certificate is required. Configure DebugSigning.local.xcconfig." >&2
  exit 1
fi

verify_identity() {
  local requirement="anchor apple generic and identifier \"$2\" and certificate leaf[subject.OU] = \"$team\""
  codesign --verify --strict -R "=$requirement" "$1"
  local designated
  designated=$(codesign --display -r- "$1" 2>&1 | sed -n 's/^designated => //p')
  if [[ -z "$designated" || "$designated" == *cdhash* ]]; then
    echo "Expected a certificate-based designated requirement for $1." >&2
    exit 1
  fi
}
verify_identity "$APP_BUNDLE" "$BUNDLE_ID"
verify_identity "$HELPER" "$BUNDLE_ID.BoringNotchXPCHelper"
codesign --verify --strict -R "=anchor apple generic and certificate leaf[subject.OU] = \"$team\"" "$MODULE"
echo "Verified Seven Island Debug and XPC signatures (team $team) at $APP_BUNDLE"
if [[ "${2:-}" == --product ]]; then exit 0; fi

# Check both mapped files for the same PID. Release builds share the executable name.
for pid in $(/usr/bin/pgrep -x 'Seven Island'); do
  if /usr/sbin/lsof -nP -a -p "$pid" -d txt "$MODULE" >/dev/null &&
     /usr/sbin/lsof -nP -a -p "$pid" -d txt "$CONTENTS/MacOS/Seven Island" >/dev/null; then
    echo "Verified Seven Island Debug (PID $pid) at $APP_BUNDLE"
    exit 0
  fi
done
echo "No running instance has loaded $MODULE" >&2
exit 1

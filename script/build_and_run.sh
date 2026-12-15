#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT_PATH="$ROOT_DIR/boringNotch.xcodeproj"
SCHEME="boringNotch"
CONFIGURATION="Debug"
DERIVED_DATA="${SEVEN_ISLAND_DERIVED_DATA:-$ROOT_DIR/build/DebugDerivedData}"
APP_NAME="Seven Island"
BUNDLE_ID="com.local.seven-island"
APP_BUNDLE="$DERIVED_DATA/Build/Products/$CONFIGURATION/$APP_NAME.app"

case "$MODE" in
  --build|build|run|--debug|debug|--logs|logs|--telemetry|telemetry|--verify|verify|--verify-lyrics) ;;
  *) echo "usage: $0 [--build|run|--debug|--logs|--telemetry|--verify|--verify-lyrics]" >&2; exit 2 ;;
esac

if [[ -f "$APP_BUNDLE/Contents/Info.plist" ]] &&
   [[ "$(plutil -extract CFBundleDisplayName raw "$APP_BUNDLE/Contents/Info.plist")" != "Seven Island Debug" ]]; then
  echo "Unexpected product at $APP_BUNDLE. Choose a clean SEVEN_ISLAND_DERIVED_DATA directory." >&2
  exit 1
fi

if [[ "$MODE" == --build || "$MODE" == build ]] && [[ -f "$APP_BUNDLE/Contents/MacOS/$APP_NAME" ]] &&
   /usr/sbin/lsof -nP -a -d txt "$APP_BUNDLE/Contents/MacOS/$APP_NAME" >/dev/null; then
  echo "This product is running. Choose another SEVEN_ISLAND_DERIVED_DATA directory." >&2
  exit 1
fi

xcodebuild \
  -project "$PROJECT_PATH" \
  -scheme "$SCHEME" \
  -configuration "$CONFIGURATION" \
  -derivedDataPath "$DERIVED_DATA" \
  -clonedSourcePackagesDirPath "$ROOT_DIR/build/DerivedData/SourcePackages" \
  -disableAutomaticPackageResolution -skipPackageUpdates -onlyUsePackageVersionsFromResolvedFile \
  build

bash "$ROOT_DIR/script/verify_debug_app.sh" "$APP_BUNDLE" --product
if [[ "$MODE" == --build || "$MODE" == build ]]; then exit 0; fi

# Request a normal quit from the project's Debug instance after successful verification.
for pid in $(/usr/bin/pgrep -x "$APP_NAME"); do
  executable="$(/bin/ps -p "$pid" -o comm=)" || continue
  if [[ "$executable" != "$ROOT_DIR"/build/*/"Seven Island.app/Contents/MacOS/Seven Island" &&
        "$executable" != "$APP_BUNDLE/Contents/MacOS/$APP_NAME" ]]; then
    echo "Another Seven Island instance is running at $executable." >&2
    exit 1
  fi
  plist="${executable%/MacOS/*}/Info.plist"
  if [[ "$(plutil -extract CFBundleDisplayName raw "$plist")" != "Seven Island Debug" ||
        "$(plutil -extract CFBundleIdentifier raw "$plist")" != "$BUNDLE_ID" ]]; then
    echo "Unexpected running product at $executable." >&2
    exit 1
  fi
  /usr/bin/osascript -l JavaScript -e "ObjC.import('AppKit'); $.NSRunningApplication.runningApplicationWithProcessIdentifier($pid).terminate"
  for attempt in {1..50}; do
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.1
  done
  if kill -0 "$pid" 2>/dev/null; then
    echo "Seven Island Debug (PID $pid) is still running." >&2
    exit 1
  fi
done

open_app() {
  /usr/bin/open -n "$APP_BUNDLE"
}

case "$MODE" in
  run)
    open_app
    ;;
  --debug|debug)
    lldb -- "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
    ;;
  --logs|logs)
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
    ;;
  --telemetry|telemetry)
    open_app
    /usr/bin/log stream --info --style compact --predicate "subsystem == \"$BUNDLE_ID\""
    ;;
  --verify|verify|--verify-lyrics)
    if [[ "$MODE" == --verify-lyrics ]]; then
      /usr/bin/open -n "$APP_BUNDLE" --args --preview-lyrics
    else
      open_app
    fi
    sleep 5
    bash "$ROOT_DIR/script/verify_debug_app.sh" "$APP_BUNDLE"
    ;;
esac

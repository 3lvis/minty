#!/usr/bin/env bash
set -euo pipefail

# Usage: ./scripts/extract_xcresult.sh [path-to-xcresult] [out-dir]
# If no xcresult path is given, auto-find the most recent one via Spotlight or DerivedData.
# Writes:
#  - $OUT_DIR/expected_failures_xcodebuild.txt  (heuristic extraction from JSON)
#  - candidate raw logs copied into $OUT_DIR as xcresult-raw-*-candidate.txt (if found)

OUT_DIR="${2:-Tests/MintyTests/Fixtures}"
mkdir -p "$OUT_DIR"

# temp files + cleanup
TMPDIR="$(mktemp -d "/tmp/extract_xcresult.XXXX")"
JSON_OUT="${TMPDIR}/xcresult.json"
IDS_OUT="${TMPDIR}/xcresult-ids.txt"
trap 'rm -rf "$TMPDIR"' EXIT

# Helper printing
echoinfo(){ printf '\033[1;34m%s\033[0m\n' "$1"; }
echoerr(){ printf '\033[1;31m%s\033[0m\n' "$1" >&2; }

# Resolve XCRESULT_PATH
if [ $# -ge 1 ] && [ -n "${1:-}" ]; then
  XCRESULT_PATH="$1"
else
  echoinfo "No .xcresult supplied — attempting to find the most recent via Spotlight (mdfind) or DerivedData..."
  # Try Spotlight first (fast)
  if command -v mdfind >/dev/null 2>&1; then
    XCRESULT_PATH="$(mdfind "kMDItemFSName == '*.xcresult'c" | head -n1 || true)"
  fi

  # Fallback: search DerivedData and choose newest by modification time (macOS stat)
  if [ -z "${XCRESULT_PATH:-}" ]; then
    if [ -d "${HOME}/Library/Developer/Xcode/DerivedData" ]; then
      XCRESULT_PATH="$(find "${HOME}/Library/Developer/Xcode/DerivedData" -type d -name '*.xcresult' -print0 2>/dev/null \
        | xargs -0 -I{} stat -f '%m %N' "{}" 2>/dev/null \
        | sort -n \
        | tail -n1 \
        | sed 's/^[0-9]* //')"
    fi
  fi
fi

# Trim any trailing colon (sometimes find output includes a :)
XCRESULT_PATH="${XCRESULT_PATH%:}"

if [ -z "${XCRESULT_PATH:-}" ]; then
  echoerr "No .xcresult found. Open Xcode -> Report navigator (⌘9), find your run, right-click -> Show in Finder, then pass the path to this script."
  exit 1
fi

if [ ! -e "$XCRESULT_PATH" ]; then
  echoerr "Path does not exist: $XCRESULT_PATH"
  exit 1
fi

echoinfo "Using .xcresult: $XCRESULT_PATH"
echoinfo "Output directory: $OUT_DIR"

# Dump JSON (uses --legacy for compatibility)
echoinfo "Dumping xcresult -> JSON (using --legacy)..."
if ! xcrun xcresulttool get --legacy --path "$XCRESULT_PATH" --format json > "$JSON_OUT" 2>/dev/null; then
  echoerr "Failed to dump .xcresult to JSON. Ensure you have Xcode installed and permissions to read the file."
  exit 1
fi

# Heuristic extraction: scan JSON for likely failure lines
TXT_OUT="${OUT_DIR}/expected_failures_xcodebuild.txt"
echoinfo "Scanning JSON for likely failure lines and writing to $TXT_OUT..."

python3 - <<PY
import json, re, os
j = json.load(open("${JSON_OUT}"))
lines = []
def walk(o):
    if isinstance(o, dict):
        for v in o.values(): walk(v)
    elif isinstance(o, list):
        for v in o: walk(v)
    elif isinstance(o, str):
        s = o.strip()
        if re.search(r'\b(error|failed|Test Case|Test Suite|\:\d+\:)', s, re.IGNORECASE):
            lines.append(s)
walk(j)
out = "${TXT_OUT}"
os.makedirs(os.path.dirname(out), exist_ok=True)
with open(out, "w") as f:
    if lines:
        f.write("\n".join(lines))
    else:
        f.write("// No likely failure lines found in xcresult JSON\n")
print("WROTE", out)
PY

# Try to extract raw log objects (use jq to gather ids if available, else use Python fallback)
echoinfo "Attempting to extract raw log objects (if present) — candidate raw logs will be copied to $OUT_DIR"
if command -v jq >/dev/null 2>&1; then
  jq -r '..|.id? // empty' "$JSON_OUT" | sort -u > "$IDS_OUT"
else
  python3 - <<PY > "$IDS_OUT"
import json,sys
j=json.load(open("${JSON_OUT}"))
ids=set()
def walk(o):
    if isinstance(o, dict):
        for k,v in o.items():
            if k=='id' and isinstance(v,str):
                ids.add(v)
            walk(v)
    elif isinstance(o, list):
        for v in o: walk(v)
walk(j)
print("\n".join(sorted(ids)))
PY
fi

while IFS= read -r id; do
  [ -z "$id" ] && continue
  out="${TMPDIR}/xcresult-raw-${id}.txt"
  if xcrun xcresulttool get --legacy --path "$XCRESULT_PATH" --id "$id" --format raw > "$out" 2>/dev/null; then
    if grep -Eiq "Test Case|Test Suite|error|failed" "$out"; then
      short="${OUT_DIR}/xcresult-raw-${id}-candidate.txt"
      cp "$out" "$short"
      echoinfo "Created candidate raw log -> $short"
    fi
  fi
done < "$IDS_OUT"

echoinfo "Done. Primary artifact: $TXT_OUT"
echoinfo "Full JSON: ${JSON_OUT}"

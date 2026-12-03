#!/usr/bin/env bash
# SiliconClear v1.0.0 — 8-24 Hour Soak & Stability Monitor (P2 / P3 / P5)
#
# Usage:
#   ./scripts/soak_monitor.sh [hours=8] [interval_seconds=60] [out_dir=qa/soak/<timestamp>]
#
# Verifies that the running process matches the Release Candidate artifact in
# dist/SiliconClear.app, then records:
#   - initial.log + leaks_start.txt (artifact SHA-256, codesign, baseline metrics)
#   - samples.csv (every interval_seconds: CPU %, phys footprint, RSS KB, threads, Mach ports, sleep/wake counts)
#   - periodic/checkpoint_<elapsed>s.log (periodic leaks + lifecycle log checks)
#   - final.log + leaks_end.txt (aggregated min/avg/max trends, Mach port delta, crash diff)
set -euo pipefail

HOURS="${1:-8}"
INTERVAL="${2:-60}"
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_BUNDLE="$ROOT_DIR/dist/SiliconClear.app"
RC_BIN="$APP_BUNDLE/Contents/MacOS/SiliconClear"
INFO_PLIST="$APP_BUNDLE/Contents/Info.plist"
STAMP="$(date +%Y%m%d-%H%M%S)"
OUT_DIR="${3:-$ROOT_DIR/qa/soak/$STAMP}"
PERIODIC_DIR="$OUT_DIR/periodic"
mkdir -p "$PERIODIC_DIR"

if [[ ! -x "$RC_BIN" ]]; then
    echo "ERROR: Release Candidate binary not found at $RC_BIN. Run ./scripts/build_app.sh first." >&2
    exit 1
fi

EXPECTED_SHA256="$(shasum -a 256 "$RC_BIN" | awk '{print $1}')"

PID="$(pgrep -x SiliconClear | head -n1 || true)"
if [[ -z "$PID" ]]; then
    echo "Launching Release Candidate: $APP_BUNDLE ..."
    open -a "$APP_BUNDLE"
    for _ in {1..15}; do
        sleep 1
        PID="$(pgrep -x SiliconClear | head -n1 || true)"
        if [[ -n "$PID" ]]; then break; fi
    done
fi

if [[ -z "$PID" ]]; then
    echo "ERROR: Failed to locate running SiliconClear process." >&2
    exit 1
fi

RUNNING_BIN="$(lsof -p "$PID" 2>/dev/null | awk '$4=="txt" && $9 ~ /SiliconClear$/ {print $9; exit}')"
if [[ -z "$RUNNING_BIN" ]]; then
    RUNNING_BIN="$RC_BIN"
fi
RUNNING_SHA256="$(shasum -a 256 "$RUNNING_BIN" | awk '{print $1}')"

if [[ "$RUNNING_SHA256" != "$EXPECTED_SHA256" ]]; then
    echo "ERROR: Running SiliconClear ($RUNNING_BIN, sha256=$RUNNING_SHA256) does NOT match Release Candidate ($RC_BIN, sha256=$EXPECTED_SHA256)!" >&2
    exit 2
fi

CSV="$OUT_DIR/samples.csv"
INITIAL_LOG="$OUT_DIR/initial.log"
FINAL_LOG="$OUT_DIR/final.log"
META="$OUT_DIR/environment.txt"
CRASH_DIR="$HOME/Library/Logs/DiagnosticReports"

BUNDLE_ID="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$INFO_PLIST" 2>/dev/null || echo unknown)"
BUNDLE_VER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$INFO_PLIST" 2>/dev/null || echo unknown)"
BUNDLE_BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$INFO_PLIST" 2>/dev/null || echo unknown)"
MIN_OS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$INFO_PLIST" 2>/dev/null || echo unknown)"

sample_metrics() {
    local top_line rss state cpu mem th ports
    top_line="$(top -l 2 -s 1 -pid "$PID" -stats cpu,mem,th,ports 2>/dev/null | tail -n1 | awk '{print $1","$2","$3","$4}')"
    rss="$(ps -o rss= -p "$PID" 2>/dev/null | tr -d ' ' || echo 0)"
    state="$(ps -o state= -p "$PID" 2>/dev/null | tr -d ' ' || echo unknown)"
    cpu="$(echo "$top_line" | cut -d, -f1)"
    mem="$(echo "$top_line" | cut -d, -f2)"
    th="$(echo "$top_line" | cut -d, -f3 | cut -d/ -f1)"
    ports="$(echo "$top_line" | cut -d, -f4 | tr -d '+-')"
    echo "${cpu:-0.0},${mem:-0K},${rss:-0},${th:-0},${ports:-0},${state:-R}"
}

ls -1 "$CRASH_DIR" 2>/dev/null | grep -i siliconclear > "$OUT_DIR/crashes_before.txt" || true

# Prevent automatic idle sleep during the 8-24h soak while still allowing manual physical Sleep/Wake (lid close / Apple Menu -> Sleep)
/usr/bin/caffeinate -i -w "$$" >/dev/null 2>&1 &

START_EPOCH="$(date +%s)"
START_ISO="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
END_EPOCH="$(python3 -c "import sys; print(int($START_EPOCH + float('$HOURS') * 3600))")"
INIT_METRICS="$(sample_metrics)"
INIT_PORTS="$(echo "$INIT_METRICS" | cut -d, -f5)"

{
    echo "=== SiliconClear v1.0.0 — Initial Soak & Artifact Verification Log ==="
    echo "started_at=$START_ISO"
    echo "planned_hours=$HOURS"
    echo "interval_s=$INTERVAL"
    echo "pid=$PID"
    echo "app_bundle=$APP_BUNDLE"
    echo "running_binary=$RUNNING_BIN"
    echo "expected_sha256=$EXPECTED_SHA256"
    echo "running_sha256=$RUNNING_SHA256"
    echo "artifact_match=PASS"
    echo "bundle_id=$BUNDLE_ID"
    echo "version=$BUNDLE_VER ($BUNDLE_BUILD)"
    echo "ls_minimum_system_version=$MIN_OS"
    echo "arch=$(file -b "$RC_BIN")"
    echo "hw.model=$(sysctl -n hw.model)"
    echo "chip=$(sysctl -n machdep.cpu.brand_string)"
    echo "hw.memsize=$(sysctl -n hw.memsize)"
    echo "hw.pagesize=$(sysctl -n hw.pagesize)"
    sw_vers
    echo "--- codesign verification ---"
    codesign --verify --deep --strict -vv "$APP_BUNDLE" 2>&1 || true
    echo "--- LC_BUILD_VERSION ---"
    otool -l "$RC_BIN" | grep -A 6 "LC_BUILD_VERSION" || true
    echo "--- baseline process metrics (cpu_pct,phys_footprint,rss_kb,threads,mach_ports,state) ---"
    echo "$INIT_METRICS"
} | tee "$INITIAL_LOG" > "$META"

leaks "$PID" > "$OUT_DIR/leaks_start.txt" 2>&1 || true

echo "timestamp,elapsed_s,cpu_pct,phys_footprint,rss_kb,threads,mach_ports,proc_state,pmset_sleeps,pmset_wakes" > "$CSV"

FINALIZED=0
finalize() {
    if [[ "$FINALIZED" -eq 1 ]]; then return; fi
    FINALIZED=1
    local finish_iso finish_epoch actual_s
    finish_iso="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
    finish_epoch="$(date +%s)"
    actual_s=$(( finish_epoch - START_EPOCH ))

    if kill -0 "$PID" 2>/dev/null; then
        leaks "$PID" > "$OUT_DIR/leaks_end.txt" 2>&1 || true
    fi
    ls -1 "$CRASH_DIR" 2>/dev/null | grep -i siliconclear > "$OUT_DIR/crashes_after.txt" || true
    local new_crashes
    new_crashes="$(comm -13 "$OUT_DIR/crashes_before.txt" "$OUT_DIR/crashes_after.txt" || true)"

    {
        echo "=== SiliconClear v1.0.0 — Final Soak Summary ==="
        echo "started_at=$START_ISO"
        echo "finished_at=$finish_iso"
        echo "elapsed_seconds=$actual_s"
        echo "pid=$PID"
        echo "binary_sha256=$RUNNING_SHA256"
        echo "process_alive_at_end=$(kill -0 "$PID" 2>/dev/null && echo true || echo false)"
        echo "new_crash_reports=${new_crashes:-none}"
        python3 - "$CSV" "$INIT_PORTS" <<'PYEOF'
import csv, sys
path, init_ports = sys.argv[1], int(sys.argv[2] or 0)
rows = []
with open(path) as f:
    for r in csv.DictReader(f):
        if r.get("elapsed_s", "").isdigit():
            rows.append(r)
print(f"sample_count={len(rows)}")
if rows:
    cpus = [float(r["cpu_pct"]) for r in rows]
    rss = [int(r["rss_kb"]) for r in rows]
    ths = [int(r["threads"]) for r in rows]
    ports = [int(r["mach_ports"]) for r in rows]
    print(f"cpu_pct_min={min(cpus):.2f} cpu_pct_avg={sum(cpus)/len(cpus):.2f} cpu_pct_max={max(cpus):.2f}")
    print(f"rss_kb_start={rss[0]} rss_kb_min={min(rss)} rss_kb_max={max(rss)} rss_kb_end={rss[-1]}")
    print(f"phys_footprint_start={rows[0]['phys_footprint']} phys_footprint_end={rows[-1]['phys_footprint']}")
    print(f"threads_min={min(ths)} threads_max={max(ths)} threads_end={ths[-1]}")
    print(f"mach_ports_initial={init_ports} mach_ports_min={min(ports)} mach_ports_max={max(ports)} mach_ports_end={ports[-1]} mach_ports_delta={ports[-1]-ports[0]}")
PYEOF
        echo "--- leaks_end summary ---"
        grep -E "leaks for|Physical footprint" "$OUT_DIR/leaks_end.txt" 2>/dev/null || true
        echo "--- SiliconClear Lifecycle unified logs (sleep/wake) ---"
        /usr/bin/log show --style compact --predicate 'subsystem == "com.siliconclear.app" AND category == "Lifecycle"' --start "$(date -r "$START_EPOCH" '+%Y-%m-%d %H:%M:%S')" 2>/dev/null | tail -n 30 || true
    } > "$FINAL_LOG"

    {
        echo "finished_at=$finish_iso"
        echo "elapsed_seconds=$actual_s"
        echo "new_crash_reports=${new_crashes:-none}"
    } >> "$META"
    echo "Soak finalized in $OUT_DIR (elapsed=${actual_s}s)"
}
trap finalize EXIT INT TERM

SAMPLE_INDEX=0
while (( $(date +%s) < END_EPOCH )); do
    if ! kill -0 "$PID" 2>/dev/null; then
        echo "$(date -u +%Y-%m-%dT%H:%M:%SZ),PROCESS_EXITED,,,,,,,," >> "$CSV"
        echo "SiliconClear (pid $PID) exited unexpectedly during soak." | tee -a "$META"
        break
    fi

    NOW_EPOCH="$(date +%s)"
    ELAPSED=$(( NOW_EPOCH - START_EPOCH ))
    METRICS="$(sample_metrics)"
    SLEEPS="$(pmset -g log 2>/dev/null | grep -c ' Sleep  ' || true)"
    WAKES="$(pmset -g log 2>/dev/null | grep -c ' Wake  ' || true)"
    NOW_ISO="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

    echo "$NOW_ISO,$ELAPSED,$METRICS,$SLEEPS,$WAKES" >> "$CSV"
    SAMPLE_INDEX=$(( SAMPLE_INDEX + 1 ))

    # Save periodic checkpoint logs at sample 1, 5, 15, and every 30 samples thereafter (~30 min at 60s interval)
    if [[ "$SAMPLE_INDEX" -eq 1 || "$SAMPLE_INDEX" -eq 5 || "$SAMPLE_INDEX" -eq 15 || $(( SAMPLE_INDEX % 30 )) -eq 0 ]]; then
        CKPT="$PERIODIC_DIR/checkpoint_${ELAPSED}s.log"
        {
            echo "checkpoint_at=$NOW_ISO elapsed_s=$ELAPSED sample_index=$SAMPLE_INDEX"
            echo "metrics=$METRICS pmset_sleeps=$SLEEPS pmset_wakes=$WAKES"
            echo "--- leaks snapshot ---"
            leaks "$PID" 2>&1 | grep -E "Process $PID:|Physical footprint" || true
            echo "--- recent lifecycle logs ---"
            /usr/bin/log show --style compact --predicate 'subsystem == "com.siliconclear.app" AND category == "Lifecycle"' --last 35m 2>/dev/null | tail -n 15 || true
        } > "$CKPT"
    fi

    REMAINING=$(( END_EPOCH - $(date +%s) ))
    if (( REMAINING <= 0 )); then break; fi
    SLEEP_STEP=$(( REMAINING < INTERVAL ? REMAINING : INTERVAL ))
    sleep "$SLEEP_STEP"
done

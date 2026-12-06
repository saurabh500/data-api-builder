#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
require_tool cargo
require_tool curl
require_tool k6
require_tool podman
require_tool python3

POINT_VUS="${POINT_VUS:-50}"
COLLECTION_VUS="${COLLECTION_VUS:-5}"
DURATION="${DURATION:-30s}"
REPEATS="${REPEATS:-3}"
RUN_ID="${RUN_ID:-$(date -u +%Y%m%dT%H%M%SZ)}"
RESULTS="$SPIKE/results/$RUN_ID"
mkdir -p "$RESULTS"

DAB_PID=""
RUST_PID=""
MONITOR_PID=""
cleanup() {
    local status=$?
    if [[ -n "$MONITOR_PID" ]]; then
        kill "$MONITOR_PID" 2>/dev/null || true
        wait "$MONITOR_PID" 2>/dev/null || true
    fi
    if [[ -n "$RUST_PID" ]]; then
        kill "$RUST_PID" 2>/dev/null || true
        wait "$RUST_PID" 2>/dev/null || true
    fi
    if [[ -n "$DAB_PID" ]]; then
        kill "$DAB_PID" 2>/dev/null || true
        wait "$DAB_PID" 2>/dev/null || true
    fi
    exit "$status"
}
trap cleanup EXIT INT TERM

"$SPIKE/scripts/sql-start.sh"

"$SPIKE/scripts/start-dab.sh" >"$RESULTS/dab.log" 2>&1 &
DAB_PID=$!
wait_for_url "http://127.0.0.1:5000/api/Author/id/1"

"$SPIKE/scripts/start-rust.sh" >"$RESULTS/rust.log" 2>&1 &
RUST_PID=$!
wait_for_url "http://127.0.0.1:5001/health"

python3 "$SPIKE/scripts/parity.py" | tee "$RESULTS/parity.json"

BASELINE_SUMMARIES=()
CANDIDATE_SUMMARIES=()
for ((run = 1; run <= REPEATS; run++)); do
    "$SPIKE/scripts/process-metrics.py" --pid "$DAB_PID" \
        --output "$RESULTS/dab-process-${run}.json" &
    MONITOR_PID=$!
    k6 run "$SPIKE/k6/read.js" \
        --env BASE_URL=http://127.0.0.1:5000 \
        --env DURATION="$DURATION" \
        --env POINT_VUS="$POINT_VUS" \
        --env COLLECTION_VUS="$COLLECTION_VUS" \
        --summary-export "$RESULTS/dab-${run}.json"
    kill "$MONITOR_PID"
    wait "$MONITOR_PID" 2>/dev/null || true
    MONITOR_PID=""
    BASELINE_SUMMARIES+=("$RESULTS/dab-${run}.json")

    "$SPIKE/scripts/process-metrics.py" --pid "$RUST_PID" \
        --output "$RESULTS/rust-process-${run}.json" &
    MONITOR_PID=$!
    k6 run "$SPIKE/k6/read.js" \
        --env BASE_URL=http://127.0.0.1:5001 \
        --env DURATION="$DURATION" \
        --env POINT_VUS="$POINT_VUS" \
        --env COLLECTION_VUS="$COLLECTION_VUS" \
        --summary-export "$RESULTS/rust-${run}.json"
    kill "$MONITOR_PID"
    wait "$MONITOR_PID" 2>/dev/null || true
    MONITOR_PID=""
    CANDIDATE_SUMMARIES+=("$RESULTS/rust-${run}.json")
done

python3 "$SPIKE/scripts/run-benchmark.py" \
    --baseline "${BASELINE_SUMMARIES[@]}" \
    --candidate "${CANDIDATE_SUMMARIES[@]}" \
    --baseline-process "$RESULTS"/dab-process-*.json \
    --candidate-process "$RESULTS"/rust-process-*.json \
    | tee "$RESULTS/report.json"

echo "Results: $RESULTS"

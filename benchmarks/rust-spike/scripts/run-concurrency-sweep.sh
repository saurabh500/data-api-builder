#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
require_tool python3

point_levels=(20 50 100 200)
collection_ratio="${COLLECTION_RATIO:-10}"
duration="${DURATION:-20s}"
repeats="${REPEATS:-1}"
run_id="${RUN_ID:-concurrency-$(date -u +%Y%m%dT%H%M%SZ)}"
result_root="$SPIKE/results/$run_id"
mkdir -p "$result_root"

summaries=()
for point_vus in "${point_levels[@]}"; do
    collection_vus=$((point_vus / collection_ratio))
    if ((collection_vus < 2)); then
        collection_vus=2
    fi

    level_id="${point_vus}-${collection_vus}"
    echo "Running $level_id VU workload"
    if POINT_VUS="$point_vus" \
        COLLECTION_VUS="$collection_vus" \
        DURATION="$duration" \
        REPEATS="$repeats" \
        RUN_ID="$run_id/level-$level_id" \
        "$SPIKE/scripts/run-benchmark.sh"; then
        summaries+=("$result_root/level-$level_id/report.json")
    else
        report="$result_root/level-$level_id/report.json"
        if [[ ! -f "$report" ]]; then
            echo "Benchmark failed before producing $report" >&2
            exit 1
        fi
        summaries+=("$report")
    fi
done

python3 "$SPIKE/scripts/compare-sweep.py" \
    --reports "${summaries[@]}" \
    --output "$result_root/sweep.json"
echo "Sweep results: $result_root/sweep.json"

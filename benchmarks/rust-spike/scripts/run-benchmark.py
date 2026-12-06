#!/usr/bin/env python3
import argparse
import json
import math
import pathlib
import statistics


def metric(summary, name):
    metrics = summary.get("metrics", {})
    if name not in metrics:
        raise ValueError(f"missing k6 metric: {name}")
    return metrics[name]


def result(path: pathlib.Path):
    with path.open() as stream:
        summary = json.load(stream)
    point = metric(summary, "http_req_duration{kind:point}")
    collection = metric(summary, "http_req_duration{kind:collection}")
    failed = metric(summary, "http_req_failed")
    requests = metric(summary, "http_reqs")
    return {
        "rate": requests["rate"],
        "errors": failed["value"],
        "point_p95": point["p(95)"],
        "point_p99": point["p(99)"],
        "collection_p95": collection["p(95)"],
        "collection_p99": collection["p(99)"],
    }


def median_result(paths):
    values = [result(path) for path in paths]
    return {
        key: statistics.median(value[key] for value in values) for key in values[0]
    }


def percent_delta(candidate, baseline):
    if baseline == 0:
        return math.inf if candidate > 0 else 0.0
    return ((candidate - baseline) / baseline) * 100


def process_result(paths):
    values = []
    for path in paths:
        with path.open() as stream:
            values.append(json.load(stream))
    return {
        key: statistics.median(value[key] for value in values)
        for key in ("cpu_cores", "max_rss_kb")
    }


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--baseline", type=pathlib.Path, nargs="+", required=True)
    parser.add_argument("--candidate", type=pathlib.Path, nargs="+", required=True)
    parser.add_argument(
        "--baseline-process", type=pathlib.Path, nargs="+", required=True
    )
    parser.add_argument(
        "--candidate-process", type=pathlib.Path, nargs="+", required=True
    )
    args = parser.parse_args()

    if len(args.baseline) != len(args.candidate):
        parser.error("baseline and candidate require the same number of runs")

    baseline = median_result(args.baseline)
    candidate = median_result(args.candidate)
    baseline_process = process_result(args.baseline_process)
    candidate_process = process_result(args.candidate_process)
    rate_gain = percent_delta(candidate["rate"], baseline["rate"])
    point_p95_change = percent_delta(
        candidate["point_p95"], baseline["point_p95"]
    )
    point_p99_change = percent_delta(
        candidate["point_p99"], baseline["point_p99"]
    )
    collection_p95_change = percent_delta(
        candidate["collection_p95"], baseline["collection_p95"]
    )
    collection_p99_change = percent_delta(
        candidate["collection_p99"], baseline["collection_p99"]
    )

    failures = []
    if candidate["errors"] >= 0.001:
        failures.append("candidate error rate must be below 0.1%")
    if rate_gain < 20:
        failures.append("throughput gain must be at least 20%")
    if max(point_p95_change, point_p99_change, collection_p95_change, collection_p99_change) > 5:
        failures.append("p95/p99 regression must be no more than 5%")

    report = {
        "go": not failures,
        "run_count": len(args.baseline),
        "aggregation": "median",
        "failures": failures,
        "baseline": baseline,
        "candidate": candidate,
        "deltas_percent": {
            "throughput": rate_gain,
            "point_p95": point_p95_change,
            "point_p99": point_p99_change,
            "collection_p95": collection_p95_change,
            "collection_p99": collection_p99_change,
            "cpu_cores": percent_delta(
                candidate_process["cpu_cores"], baseline_process["cpu_cores"]
            ),
            "max_rss": percent_delta(
                candidate_process["max_rss_kb"], baseline_process["max_rss_kb"]
            ),
        },
        "process": {
            "baseline": baseline_process,
            "candidate": candidate_process,
        },
    }
    print(json.dumps(report, indent=2))
    return 0 if not failures else 1


if __name__ == "__main__":
    raise SystemExit(main())

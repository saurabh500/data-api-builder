#!/usr/bin/env python3
import argparse
import json
import pathlib
import re


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--reports", nargs="+", required=True, type=pathlib.Path)
    parser.add_argument("--output", required=True, type=pathlib.Path)
    args = parser.parse_args()

    levels = []
    for path in args.reports:
        match = re.search(r"level-(\d+)-(\d+)", str(path))
        if not match:
            raise ValueError(f"cannot derive VU level from {path}")
        with path.open() as stream:
            report = json.load(stream)
        baseline = report["baseline"]
        candidate = report["candidate"]
        levels.append(
            {
                "point_vus": int(match.group(1)),
                "collection_vus": int(match.group(2)),
                "total_vus": int(match.group(1)) + int(match.group(2)),
                "baseline_rps": baseline["rate"],
                "candidate_rps": candidate["rate"],
                "throughput_delta_percent": report["deltas_percent"]["throughput"],
                "baseline_point_p99": baseline["point_p99"],
                "candidate_point_p99": candidate["point_p99"],
                "baseline_collection_p99": baseline["collection_p99"],
                "candidate_collection_p99": candidate["collection_p99"],
                "candidate_errors": candidate["errors"],
            }
        )

    result = {"levels": sorted(levels, key=lambda level: level["total_vus"])}
    args.output.write_text(json.dumps(result, indent=2) + "\n")
    print(json.dumps(result, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

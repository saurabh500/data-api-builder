#!/usr/bin/env python3
import argparse
import json
import urllib.error
import urllib.request


def get_json(base_url: str, path: str):
    request = urllib.request.Request(
        base_url.rstrip("/") + path, headers={"Accept": "application/json"}
    )
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return response.status, json.loads(response.read())
    except urllib.error.HTTPError as error:
        return error.code, error.read().decode("utf-8")


def normalize(payload, baseline: str, candidate: str):
    if isinstance(payload, tuple):
        return tuple(normalize(value, baseline, candidate) for value in payload)
    if isinstance(payload, dict):
        return {key: normalize(value, baseline, candidate) for key, value in payload.items()}
    if isinstance(payload, list):
        return [normalize(value, baseline, candidate) for value in payload]
    if isinstance(payload, str):
        return payload.replace(baseline.rstrip("/"), "<origin>").replace(
            candidate.rstrip("/"), "<origin>"
        )
    return payload


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--baseline", default="http://127.0.0.1:5000")
    parser.add_argument("--candidate", default="http://127.0.0.1:5001")
    args = parser.parse_args()

    paths = (
        "/api/Author/id/1",
        "/api/Author/id/125",
        "/api/Author/id/2147483647",
        "/api/Author?$first=100",
    )
    failures = []
    for path in paths:
        baseline = get_json(args.baseline, path)
        candidate = get_json(args.candidate, path)
        normalized_baseline = normalize(baseline, args.baseline, args.candidate)
        normalized_candidate = normalize(candidate, args.baseline, args.candidate)
        if normalized_baseline != normalized_candidate:
            failures.append(
                {
                    "path": path,
                    "baseline": normalized_baseline,
                    "candidate": normalized_candidate,
                }
            )

    if failures:
        print(json.dumps({"parity": False, "failures": failures}, indent=2))
        return 1

    print(json.dumps({"parity": True, "cases": len(paths)}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

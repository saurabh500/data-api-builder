# DAB Rust rewrite spike

This is the Phase 0–2 feasibility harness for a Data API builder rewrite using
Axum and `mssql-rs`. It measures the current .NET service and the smallest
end-to-end Rust SQL Server read slice against the same Podman SQL Server
container and data.

`mssql-rs` is pinned to the official repository revision
`650bae6080787075030152c5986af48c0e8627be` because that revision's 0.6 API was
not yet published to crates.io when this spike was created.

## Prerequisites

- Podman
- .NET 10 SDK
- Rust 1.95 or newer
- k6
- Python 3

The scripts use `mcr.microsoft.com/mssql/server:2022-latest`, port `14330`, and
the password `DabBench!23456789` by default. Set `MSSQL_PASSWORD`, `SQL_IMAGE`,
`MSSQL_PORT`, or `SQL_MEMORY` before running to override them.

## Run

```bash
benchmarks/rust-spike/scripts/run-benchmark.sh
```

The runner starts a named Podman container, initializes `DabBench`, launches
the .NET and Rust services, checks response parity, executes the same k6
workload against both, and writes raw metrics under `results/<UTC timestamp>/`.

The default workload saturates anonymous point reads and 100-row collection
reads with fixed virtual-user counts. Tune it with `POINT_VUS`,
`COLLECTION_VUS`, `DURATION`, and `REPEATS`; the report uses median achieved
request rate and records CPU/RSS samples for each run. The Rust pool defaults to
100 connections to match SqlClient's default maximum pool size.

## Go/no-go gate

The report exits successfully only when:

- response parity succeeds;
- candidate request failures remain below 0.1%;
- sustained throughput is at least 20% higher;
- no p95/p99 latency metric regresses by more than 5%.

To test increasing concurrency rather than one operating point, run:

```bash
benchmarks/rust-spike/scripts/run-concurrency-sweep.sh
```

The sweep defaults to 22, 55, 110, and 220 total VUs and records both achieved
throughput and p99 at each level.

CPU and RSS are sampled by this harness but must still be reproduced on the final
isolated benchmark host before approving a full rewrite.

## Initial decision result

Run `decision3-20261206T040731Z` used 50 point-read VUs, 5 collection-read VUs,
20-second runs, and three repetitions against SQL Server in Podman. Both
application pools were limited to 100 connections.

| Metric | .NET median | Rust median | Delta |
|---|---:|---:|---:|
| Throughput | 16,600 req/s | 17,201 req/s | +3.6% |
| Point p99 | 7.84 ms | 6.01 ms | -23.3% |
| Collection p99 | 10.23 ms | 6.30 ms | -38.4% |
| Process CPU | 6.93 cores | 3.71 cores | -46.4% |
| Peak RSS | 230,112 KiB | 33,108 KiB | -85.6% |

That fixed operating point remained **below the full-rewrite throughput gate**:
response parity passed, tails and resources improved substantially, but the
throughput gain was below 20%. It remains an early discriminator rather than a
final production benchmark.

## Concurrent capacity result

The original 55-VU result is one operating point and cannot answer whether an
implementation can serve more concurrent traffic. A later sweep measured 22,
55, 110, and 220 total VUs:

| Total VUs | DAB req/s | Rust req/s | Rust delta |
|---:|---:|---:|---:|
| 22 | 13,022 | 11,965 | -8.1% |
| 55 | 13,570 | 17,164 | +26.5% |
| 110 | 11,627 | 17,184 | +47.8% |
| 220 | 9,574 | 19,333 | +101.9% |

The 220-VU case was repeated three times. Median results from
`concurrency220-confirm-20261206T085042Z` were:

| Metric | DAB | Rust | Delta |
|---|---:|---:|---:|
| Throughput | 11,297 req/s | 19,567 req/s | +73.2% |
| Point p99 | 44.9 ms | 16.9 ms | -62.4% |
| Collection p99 | 48.2 ms | 17.2 ms | -64.2% |
| Process CPU | 6.12 cores | 3.97 cores | -35.1% |
| Peak RSS | 244,956 KiB | 70,412 KiB | -71.3% |

The evidence supports a narrower conclusion: on this read-only SQL Server
workload, the Rust spike is not faster at low concurrency but has substantially
more headroom as request concurrency rises. This does not yet prove a full DAB
rewrite will deliver the same result because config parsing, authorization,
GraphQL, MCP, CRUD writes, telemetry, and hot reload are not present in the
candidate.

The high-concurrency result clears the 20% throughput gate for this read-only
slice, but a full-rewrite decision still requires isolated-host repetition and
broader CRUD, auth, config, GraphQL, MCP, telemetry, and hot-reload workloads.

## Manual lifecycle

```bash
benchmarks/rust-spike/scripts/sql-start.sh
benchmarks/rust-spike/scripts/start-dab.sh
benchmarks/rust-spike/scripts/start-rust.sh
benchmarks/rust-spike/scripts/sql-stop.sh
```

The manual start commands intentionally run in the foreground.

#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../.." && pwd)"
SPIKE="$ROOT/benchmarks/rust-spike"

SQL_CONTAINER="${SQL_CONTAINER:-dab-rust-bench-sql}"
SQL_HOST="${MSSQL_HOST:-127.0.0.1}"
SQL_PORT="${MSSQL_PORT:-14330}"
SQL_DATABASE="${MSSQL_DATABASE:-DabBench}"
SQL_USER="${MSSQL_USER:-sa}"
SQL_PASSWORD="${MSSQL_PASSWORD:-DabBench!23456789}"
SQL_IMAGE="${SQL_IMAGE:-mcr.microsoft.com/mssql/server:2022-latest}"
SQL_MEMORY="${SQL_MEMORY:-4g}"

export MSSQL_HOST="$SQL_HOST"
export MSSQL_PORT="$SQL_PORT"
export MSSQL_DATABASE="$SQL_DATABASE"
export MSSQL_USER="$SQL_USER"
export MSSQL_PASSWORD="$SQL_PASSWORD"
export MSSQL_POOL_SIZE="${MSSQL_POOL_SIZE:-100}"
export DAB_CONNECTION_STRING="Server=tcp:${SQL_HOST},${SQL_PORT};Database=${SQL_DATABASE};User ID=${SQL_USER};Password=${SQL_PASSWORD};Encrypt=True;TrustServerCertificate=True;MultipleActiveResultSets=False;Connection Timeout=30;"

wait_for_url() {
    local url="$1"
    local attempts="${2:-120}"

    for ((attempt = 1; attempt <= attempts; attempt++)); do
        if curl --silent --fail --output /dev/null "$url"; then
            return
        fi
        sleep 1
    done

    echo "Timed out waiting for $url" >&2
    return 1
}

require_tool() {
    command -v "$1" >/dev/null || {
        echo "Required tool is missing: $1" >&2
        exit 1
    }
}

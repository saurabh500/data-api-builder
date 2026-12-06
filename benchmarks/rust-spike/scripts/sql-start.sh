#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
require_tool podman

if podman container exists "$SQL_CONTAINER"; then
    podman rm --force "$SQL_CONTAINER" >/dev/null
fi

podman run \
    --detach \
    --name "$SQL_CONTAINER" \
    --env ACCEPT_EULA=Y \
    --env MSSQL_PID=Developer \
    --env MSSQL_SA_PASSWORD="$SQL_PASSWORD" \
    --memory "$SQL_MEMORY" \
    --publish "${SQL_PORT}:1433" \
    "$SQL_IMAGE" >/dev/null

for ((attempt = 1; attempt <= 120; attempt++)); do
    if podman exec "$SQL_CONTAINER" \
        /opt/mssql-tools18/bin/sqlcmd \
        -S localhost -U "$SQL_USER" -P "$SQL_PASSWORD" -C -b \
        -Q "SELECT 1" >/dev/null 2>&1; then
        podman exec --interactive "$SQL_CONTAINER" \
            /opt/mssql-tools18/bin/sqlcmd \
            -S localhost -U "$SQL_USER" -P "$SQL_PASSWORD" -C -b \
            < "$SPIKE/sql/schema.sql"
        echo "SQL Server is ready at $SQL_HOST:$SQL_PORT"
        exit 0
    fi
    sleep 2
done

echo "SQL Server did not become ready. Container logs:" >&2
podman logs "$SQL_CONTAINER" >&2
exit 1

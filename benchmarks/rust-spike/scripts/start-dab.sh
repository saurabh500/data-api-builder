#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
require_tool curl

DOTNET="${DOTNET:-$HOME/.dotnet/dotnet}"
if [[ ! -x "$DOTNET" ]]; then
    echo "Missing .NET 10. Set DOTNET to the dotnet executable." >&2
    exit 1
fi

export ASPNETCORE_URLS="${DAB_URL:-http://127.0.0.1:5000}"
export ASPNETCORE_ENVIRONMENT=Production
export DAB_TELEMETRY_OPT_OUT=1

if [[ ! -f "$ROOT/src/out/cli/net10.0/Microsoft.DataApiBuilder.dll" ]]; then
    "$DOTNET" build "$ROOT/src/Cli/Cli.csproj" --configuration Release --nologo
fi

exec "$DOTNET" \
    "$ROOT/src/out/cli/net10.0/Microsoft.DataApiBuilder.dll" \
    start \
    --config "$SPIKE/dab-config.json" \
    --no-https-redirect \
    --log-level Warning

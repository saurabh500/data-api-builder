#!/usr/bin/env bash
set -euo pipefail

source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
require_tool podman

if podman container exists "$SQL_CONTAINER"; then
    podman rm --force "$SQL_CONTAINER" >/dev/null
fi

#!/usr/bin/env bash
#
# Record the peak memory of each runner container while CI runs, so pool
# mem_limit values can be set from measurements instead of guesses.
#
#   ./memwatch.sh [interval_seconds] [name_filter]
#
# Run it on the Docker host, start some CI, then press Ctrl-C: it prints the
# highest MEM USAGE it saw per container (docker's own figure, which leaves out
# reclaimable page cache, so it is what the memory limit actually bites on).
# A runner container is ephemeral and keeps its name across jobs, so the peak is
# per container, not per job: run one workflow at a time to attribute it.
# Sampling is coarse: each `docker stats` call itself takes a second or two on
# top of the interval, so a short spike can be missed. Treat the peak as a floor
# and leave headroom above it.

set -euo pipefail

interval="${1:-2}"
filter="${2:-gh-runner}"

[[ "${interval}" =~ ^[1-9][0-9]*$ ]] || { echo "interval must be a positive whole number of seconds" >&2; exit 2; }
command -v docker >/dev/null || { echo "docker not found; run this on the Docker host" >&2; exit 2; }

declare -A peak_mib=() limit=()

to_mib() {
    # docker prints e.g. 512MiB, 1.5GiB, 800kB
    awk -v s="$1" 'BEGIN {
        n = s + 0
        if (s ~ /GiB/) n *= 1024
        else if (s ~ /KiB|kB/) n /= 1024
        else if (s ~ /B$/ && s !~ /MiB/) n /= 1048576
        printf "%d", int(n) + (n > int(n) ? 1 : 0)
    }'
}

summary() {
    echo
    echo "peak memory seen (MiB) -- container: peak / limit"
    (( ${#peak_mib[@]} )) || { echo "(no matching containers seen)"; return 0; }
    for name in "${!peak_mib[@]}"; do
        printf '%s: %s / %s\n' "${name}" "${peak_mib[${name}]}" "${limit[${name}]:-?}"
    done | sort
}
trap 'summary; exit 0' INT TERM

echo "sampling '${filter}' containers every ${interval}s; Ctrl-C to stop"
while true; do
    # Read into a variable first: a failing docker (daemon down, no permission)
    # inside a process substitution would be swallowed and the loop would spin
    # on empty samples while looking healthy.
    if ! sample="$(docker stats --no-stream --format '{{.Name}}|{{.MemUsage}}')"; then
        echo "docker stats failed; stopping" >&2
        summary
        exit 1
    fi
    while IFS='|' read -r name usage; do
        [[ "${name}" == *"${filter}"* ]] || continue
        used="$(to_mib "${usage%% / *}")"
        limit[${name}]="$(to_mib "${usage##* / }")"
        if (( used > ${peak_mib[${name}]:-0} )); then
            peak_mib[${name}]="${used}"
        fi
    done <<< "${sample}"
    sleep "${interval}"
done

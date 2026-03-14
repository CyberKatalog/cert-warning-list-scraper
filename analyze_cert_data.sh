#!/bin/bash
# Generates a summary report from downloaded CERT.PL domain action log metadata.

set -euo pipefail

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DATA_DIR="${SCRIPT_DIR}/data"
METADATA_FILE="${SCRIPT_DIR}/metadata.json"
REPORT_DIR="${SCRIPT_DIR}/reports"
SUMMARY_FILE="${REPORT_DIR}/summary.txt"

# ---------------------------------------------------------------------------
# Validation
# ---------------------------------------------------------------------------
if [ ! -d "$DATA_DIR" ]; then
  echo "Error: data directory not found at $DATA_DIR" >&2
  exit 1
fi

if [ ! -f "$METADATA_FILE" ]; then
  echo "Error: metadata file not found at $METADATA_FILE" >&2
  exit 1
fi

mkdir -p "$REPORT_DIR"

# ---------------------------------------------------------------------------
# Report header
# ---------------------------------------------------------------------------
{
  echo "CERT.PL Domain Actions — Summary Report"
  echo "Generated on: $(date)"
  echo "------------------------------------------"
  echo ""
} >"$SUMMARY_FILE"

# ---------------------------------------------------------------------------
# Per-file table
# ---------------------------------------------------------------------------
{
  echo "Files available:"
  echo ""
  printf "%-22s %-15s %-12s %-22s %-22s\n" \
    "Filename" "Size (bytes)" "Downloads" "Last Success" "Last Check"
  printf "%-22s %-15s %-12s %-22s %-22s\n" \
    "--------" "------------" "---------" "------------" "----------"
} >>"$SUMMARY_FILE"

jq -r '
  to_entries
  | sort_by(.key)
  | .[]
  | [.key, .value.size, .value.download_count, .value.last_success, .value.last_check]
  | @tsv
' "$METADATA_FILE" |
  while IFS=$'\t' read -r filename size downloads last_success last_check; do
    printf "%-22s %-15s %-12s %-22s %-22s\n" \
      "$filename" "$size" "$downloads" "$last_success" "$last_check" \
      >>"$SUMMARY_FILE"
  done

# ---------------------------------------------------------------------------
# Totals
# ---------------------------------------------------------------------------
{
  echo ""

  log_count=$(find "$DATA_DIR" -maxdepth 1 -name "*.log" | wc -l | tr -d ' ')
  if [ "$log_count" -gt 0 ]; then
    total_size=$(du -h -c "$DATA_DIR"/*.log 2>/dev/null | awk '/total/ { print $1 }')
    echo "Total size: ${total_size} (${log_count} files)"
  else
    echo "Total size: 0 (no .log files found)"
  fi

  echo ""
} >>"$SUMMARY_FILE"

# ---------------------------------------------------------------------------
# Failure detection
# A failed download updates last_check but not last_success, so the two
# timestamps diverge when the most recent attempt did not succeed.
# ---------------------------------------------------------------------------
{
  echo "Recent download failures:"

  failures=$(jq -r '
    to_entries[]
    | select(.value.last_success != .value.last_check)
    | .key
  ' "$METADATA_FILE")

  if [ -z "$failures" ]; then
    echo "No recent failures detected."
  else
    echo "$failures"
  fi

  echo ""
} >>"$SUMMARY_FILE"

# ---------------------------------------------------------------------------
# Full per-file statistics
# ---------------------------------------------------------------------------
{
  echo "Download statistics:"
  echo "------------------------------------------"

  jq -r '
    to_entries
    | sort_by(.key)
    | .[]
    | "File: \(.key)\n" +
      "  URL:           \(.value.url)\n" +
      "  Size:          \(.value.size) bytes\n" +
      "  Checksum:      \(.value.checksum)\n" +
      "  Download time: \(.value.download_time_seconds) seconds\n" +
      "  Last success:  \(.value.last_success)\n" +
      "  Last check:    \(.value.last_check)\n" +
      "  Downloads:     \(.value.download_count)\n"
  ' "$METADATA_FILE"
} >>"$SUMMARY_FILE"

echo "Summary report written to $SUMMARY_FILE"

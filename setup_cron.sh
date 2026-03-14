#!/bin/bash
# Configures cron jobs for automated CERT.PL domain action log downloads.

set -euo pipefail

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DOWNLOAD_SCRIPT="${SCRIPT_DIR}/download_cert_files.sh"
ANALYZE_SCRIPT="${SCRIPT_DIR}/analyze_cert_data.sh"
LOG_FILE="${SCRIPT_DIR}/cron_download.log"

# ---------------------------------------------------------------------------
# Ensure scripts are executable
# ---------------------------------------------------------------------------
chmod +x "$DOWNLOAD_SCRIPT"
chmod +x "$ANALYZE_SCRIPT"

# ---------------------------------------------------------------------------
# Prepare directory structure
# ---------------------------------------------------------------------------
mkdir -p "${SCRIPT_DIR}/data"
mkdir -p "${SCRIPT_DIR}/reports"

# ---------------------------------------------------------------------------
# Configure cron
# ---------------------------------------------------------------------------
echo "Current cron jobs for $(whoami):"
crontab -l 2>/dev/null || true

# Use mktemp so the temp file is unique and isolated to this run
tmp_crontab=$(mktemp)
trap 'rm -f "$tmp_crontab"' EXIT

crontab -l 2>/dev/null >"$tmp_crontab" || true

if grep -qF "$DOWNLOAD_SCRIPT" "$tmp_crontab"; then
  echo ""
  echo "Cron job for CERT.PL downloads already exists:"
  grep -F "$DOWNLOAD_SCRIPT" "$tmp_crontab"
else
  echo ""
  echo "No existing cron job found — adding schedule:"
  echo "  Download : daily at 03:00"
  echo "  Analyze  : daily at 03:30"

  {
    echo ""
    echo "# CERT.PL domain action log download — runs daily at 03:00"
    echo "0 3 * * * $DOWNLOAD_SCRIPT >> $LOG_FILE 2>&1"
    echo "# CERT.PL domain action log analysis — runs daily at 03:30"
    echo "30 3 * * * $ANALYZE_SCRIPT >> $LOG_FILE 2>&1"
  } >>"$tmp_crontab"

  crontab "$tmp_crontab"
  echo "Cron jobs added successfully."
fi

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
echo ""
echo "Directory structure is ready."
echo ""
echo "Run manually at any time:"
echo "  $DOWNLOAD_SCRIPT"
echo "  $ANALYZE_SCRIPT"
echo ""
echo "Logs will be written to: $LOG_FILE"

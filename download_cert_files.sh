#!/bin/bash
# Downloads CERT.PL domain action logs and maintains metadata for each file.

set -euo pipefail

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DOWNLOAD_DIR="${SCRIPT_DIR}/data"
METADATA_FILE="${SCRIPT_DIR}/metadata.json"
CURRENT_YEAR=$(date +%Y)
BASE_URL="https://hole.cert.pl/domains/v2"
START_YEAR=2020

# ---------------------------------------------------------------------------
# Initialisation
# ---------------------------------------------------------------------------
mkdir -p "$DOWNLOAD_DIR"

if [ ! -f "$METADATA_FILE" ]; then
  echo "{}" >"$METADATA_FILE"
fi

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

log() {
  echo "[$(date +"%Y-%m-%d %H:%M:%S")] $*"
}

calculate_checksum() {
  shasum -a 256 "$1" | cut -d ' ' -f 1
}

# Atomically rewrite metadata using a temp file so a crash mid-write cannot
# corrupt the JSON file.
jq_inplace() {
  local filter="$1"
  shift
  local tmp
  tmp=$(mktemp)
  jq "$filter" "$@" "$METADATA_FILE" >"$tmp" && mv "$tmp" "$METADATA_FILE"
}

# update_metadata FILE URL DOWNLOAD_TIME_SECONDS SUCCESS(true|false)
update_metadata() {
  local file="$1"
  local url="$2"
  local download_time="$3"
  local success="$4"
  local basename
  basename=$(basename "$file")
  local filesize
  local timestamp
  timestamp=$(date +"%Y-%m-%d %H:%M:%S")

  if [[ "$OSTYPE" == "darwin"* ]]; then
    filesize=$(stat -f %z "$file")
  else
    filesize=$(stat -c %s "$file")
  fi

  local checksum
  checksum=$(calculate_checksum "$file")

  if jq -e ".\"$basename\"" "$METADATA_FILE" >/dev/null 2>&1; then
    # Entry exists — update fields depending on outcome
    if [ "$success" = "true" ]; then
      jq_inplace \
        --arg key      "$basename" \
        --arg url      "$url" \
        --argjson size "$filesize" \
        --arg checksum "$checksum" \
        --argjson dt   "$download_time" \
        --arg ts       "$timestamp" \
        '.[$key].url                  = $url   |
         .[$key].size                 = $size  |
         .[$key].checksum             = $checksum |
         .[$key].download_time_seconds = $dt   |
         .[$key].last_success         = $ts    |
         .[$key].last_check           = $ts'
    else
      jq_inplace \
        --arg key "$basename" \
        --arg ts  "$timestamp" \
        '.[$key].last_check = $ts'
    fi
  else
    # New entry — initialise download_count to 0; it will be incremented by
    # the caller immediately after this function returns.
    jq_inplace \
      --arg key      "$basename" \
      --arg url      "$url" \
      --argjson size "$filesize" \
      --arg checksum "$checksum" \
      --argjson dt   "$download_time" \
      --arg ts       "$timestamp" \
      '.[$key] = {
         "url":                   $url,
         "size":                  $size,
         "checksum":              $checksum,
         "download_time_seconds": $dt,
         "last_success":          $ts,
         "last_check":            $ts,
         "download_count":        0
       }'
  fi
}

increment_download_count() {
  local basename="$1"
  jq_inplace \
    --arg key "$basename" \
    '.[$key].download_count += 1'
}

# ---------------------------------------------------------------------------
# Main loop
# ---------------------------------------------------------------------------
for year in $(seq "$START_YEAR" "$CURRENT_YEAR"); do
  filename="actions_${year}.log"
  url="${BASE_URL}/${filename}"
  output_file="${DOWNLOAD_DIR}/${filename}"
  temp_file="${DOWNLOAD_DIR}/.${filename}.tmp"

  log "Processing $filename..."

  start_time=$(date +%s)

  if curl -s -f -o "$temp_file" "$url"; then
    end_time=$(date +%s)
    download_time=$((end_time - start_time))

    if [ -f "$output_file" ]; then
      existing_checksum=$(calculate_checksum "$output_file")
      new_checksum=$(calculate_checksum "$temp_file")

      if [ "$existing_checksum" != "$new_checksum" ]; then
        log "Checksum changed for $filename — updating file"
        mv "$temp_file" "$output_file"
        update_metadata "$output_file" "$url" "$download_time" "true"
        increment_download_count "$filename"
      else
        log "No changes detected for $filename"
        rm "$temp_file"
        update_metadata "$output_file" "$url" "$download_time" "true"
      fi
    else
      log "New file downloaded: $filename"
      mv "$temp_file" "$output_file"
      update_metadata "$output_file" "$url" "$download_time" "true"
      increment_download_count "$filename"
    fi
  else
    log "ERROR: Failed to download $filename"
    end_time=$(date +%s)
    download_time=$((end_time - start_time))

    if [ -f "$output_file" ]; then
      update_metadata "$output_file" "$url" "$download_time" "false"
    fi

    [ -f "$temp_file" ] && rm "$temp_file"
  fi
done

log "Download process completed"

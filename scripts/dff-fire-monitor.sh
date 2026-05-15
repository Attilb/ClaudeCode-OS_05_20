#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════════
# DFF Campaign Anomaly Monitor v1.0
# Watches railway logs for 4 trip conditions and auto-trips killswitch.
# Started pre-campaign, runs minimum 24h.
# ═══════════════════════════════════════════════════════════════════════
set -uo pipefail

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIALER_DIR="/Users/dranosmoltbot/.openclaw/workspace/stride-vapi-dialer"
STATE_FILE="/tmp/dff-fire-monitor-state.json"
LOG_FILE="/tmp/dff-fire-monitor.log"
KILLSWITCH="$PROJECT_ROOT/scripts/killswitch.sh"
NOTIFY="$PROJECT_ROOT/scripts/notify.sh"
POLL_INTERVAL=30  # seconds between log fetches
FETCH_WINDOW=45   # seconds of log overlap per fetch (> POLL_INTERVAL to avoid gaps)

# ─── Logging ───────────────────────────────────────────────────────────
log() {
  local ts
  ts="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  printf '[%s] %s\n' "$ts" "$*" >> "$LOG_FILE"
}

# ─── Initialise state ─────────────────────────────────────────────────
init_state() {
  if [[ ! -f "$STATE_FILE" ]]; then
    cat > "$STATE_FILE" <<EOFSTATE
{
  "sms_per_contact": {},
  "pdf_per_contact": {},
  "offer_tagged_contacts": {},
  "minute_buckets": {},
  "seen_timestamps": {},
  "last_fetch_ts": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "started_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "trips_fired": []
}
EOFSTATE
    log "State file initialised at $STATE_FILE"
  else
    log "Resuming with existing state at $STATE_FILE"
  fi
}

# ─── Trip killswitch ──────────────────────────────────────────────────
trip_killswitch() {
  local trip_type="$1"
  local contact_id="$2"
  local evidence="$3"

  log "TRIP DETECTED: $trip_type | contact=$contact_id"
  log "Evidence: $evidence"

  # Fire killswitch
  "$KILLSWITCH" on "anomaly: $trip_type on contact $contact_id" 2>&1 | while IFS= read -r l; do log "killswitch: $l"; done

  # Notify Dwight + Nichole
  local msg
  msg="ANOMALY DETECTED -- killswitch tripped

TRIP: $trip_type
Contact: $contact_id
Evidence: $evidence

Killswitch is NOW ON. Campaign paused. Review before resuming."

  "$NOTIFY" "$msg" 2>&1 | while IFS= read -r l; do log "notify: $l"; done

  # Record trip in state
  local tmp
  tmp=$(mktemp)
  jq --arg t "$trip_type" --arg c "$contact_id" --arg e "$evidence" --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    '.trips_fired += [{"trip": $t, "contact": $c, "evidence": $e, "at": $ts}]' \
    "$STATE_FILE" > "$tmp" && mv "$tmp" "$STATE_FILE"

  log "Killswitch tripped and notification sent for $trip_type"
}

# ─── Process a single log line ────────────────────────────────────────
process_line() {
  local line="$1"

  # Parse outer JSON fields
  local ts msg
  ts=$(printf '%s' "$line" | jq -r '.timestamp // empty' 2>/dev/null) || return 0
  msg=$(printf '%s' "$line" | jq -r '.message // empty' 2>/dev/null) || return 0
  [[ -z "$msg" || -z "$ts" ]] && return 0

  # Dedup: skip if we've already processed this exact timestamp
  local seen
  seen=$(jq -r --arg k "$ts" '.seen_timestamps[$k] // "no"' "$STATE_FILE" 2>/dev/null)
  [[ "$seen" == "yes" ]] && return 0

  # Mark as seen (batch cleanup every 100 entries happens in main loop)
  local tmp
  tmp=$(mktemp)
  jq --arg k "$ts" '.seen_timestamps[$k] = "yes"' "$STATE_FILE" > "$tmp" && mv "$tmp" "$STATE_FILE"

  # Strip ANSI colour codes from message
  local clean_msg
  clean_msg=$(printf '%s' "$msg" | perl -pe 's/\e\[[0-9;]*m//g')

  # Extract embedded JSON (everything from first { onwards)
  local embedded_json=""
  if [[ "$clean_msg" == *"{"* ]]; then
    embedded_json="${clean_msg#*\{}"
    embedded_json="{$embedded_json"
  fi

  # Extract contactId from embedded JSON
  local contact_id=""
  if [[ -n "$embedded_json" ]]; then
    contact_id=$(printf '%s' "$embedded_json" | jq -r '.contactId // empty' 2>/dev/null) || true
  fi

  # ── TRIP-1: Duplicate outbound SMS within 24h per contact ──
  if [[ "$clean_msg" == *"Stride SMS sent"* || "$clean_msg" == *"SMS sent to"* ]]; then
    if [[ -n "$contact_id" ]]; then
      local current_count
      current_count=$(jq -r --arg c "$contact_id" '.sms_per_contact[$c] // 0' "$STATE_FILE")
      current_count=$((current_count + 1))

      tmp=$(mktemp)
      jq --arg c "$contact_id" --argjson n "$current_count" \
        '.sms_per_contact[$c] = $n' "$STATE_FILE" > "$tmp" && mv "$tmp" "$STATE_FILE"

      log "SMS tracked: contact=$contact_id count=$current_count"

      if [[ $current_count -gt 1 ]]; then
        trip_killswitch "TRIP-1" "$contact_id" \
          "Contact received $current_count outbound SMS within monitoring window (24h limit: 1)"
      fi
    fi

    # ── TRIP-4: Bulk rate >200/min ──
    # Bucket by minute (YYYY-MM-DDTHH:MM)
    local minute_key
    minute_key=$(printf '%s' "$ts" | cut -c1-16)  # 2026-05-15T16:01
    local bucket_count
    bucket_count=$(jq -r --arg k "$minute_key" '.minute_buckets[$k] // 0' "$STATE_FILE")
    bucket_count=$((bucket_count + 1))

    tmp=$(mktemp)
    jq --arg k "$minute_key" --argjson n "$bucket_count" \
      '.minute_buckets[$k] = $n' "$STATE_FILE" > "$tmp" && mv "$tmp" "$STATE_FILE"

    if [[ $bucket_count -gt 200 ]]; then
      trip_killswitch "TRIP-4" "BULK-RATE" \
        "Minute $minute_key: $bucket_count SMS sent (threshold: 200/min, normal pace: 20/min)"
    fi
  fi

  # ── TRIP-2: Canned ack escape ──
  if [[ "$clean_msg" == *"canned ack SMS sent"* ]]; then
    if [[ -n "$contact_id" ]]; then
      local has_offer
      has_offer=$(jq -r --arg c "$contact_id" '.offer_tagged_contacts[$c] // "no"' "$STATE_FILE")

      log "Canned ack detected: contact=$contact_id offer_tagged=$has_offer"

      if [[ "$has_offer" == "yes" ]]; then
        trip_killswitch "TRIP-2" "$contact_id" \
          "Canned ack SMS sent to contact already tagged offer-sent-sms/escalation (patches eb327af/4a4dfeb should block this)"
      fi
    fi
  fi

  # Track contacts that receive offers (for TRIP-2 and TRIP-3)
  if [[ "$clean_msg" == *"admin/fire-pdf-sms success"* ]]; then
    if [[ -n "$contact_id" ]]; then
      # Mark as offer-tagged (for TRIP-2)
      tmp=$(mktemp)
      jq --arg c "$contact_id" '.offer_tagged_contacts[$c] = "yes"' "$STATE_FILE" > "$tmp" && mv "$tmp" "$STATE_FILE"

      # ── TRIP-3: Duplicate PDF per contact ──
      local pdf_count
      pdf_count=$(jq -r --arg c "$contact_id" '.pdf_per_contact[$c] // 0' "$STATE_FILE")
      pdf_count=$((pdf_count + 1))

      tmp=$(mktemp)
      jq --arg c "$contact_id" --argjson n "$pdf_count" \
        '.pdf_per_contact[$c] = $n' "$STATE_FILE" > "$tmp" && mv "$tmp" "$STATE_FILE"

      log "PDF send tracked: contact=$contact_id count=$pdf_count"

      if [[ $pdf_count -gt 1 ]]; then
        trip_killswitch "TRIP-3" "$contact_id" \
          "Contact received $pdf_count PDFs within monitoring window (limit: 1)"
      fi
    fi
  fi
}

# ─── State cleanup (prevent unbounded growth) ─────────────────────────
cleanup_state() {
  local ts_count
  ts_count=$(jq '.seen_timestamps | length' "$STATE_FILE" 2>/dev/null || echo 0)
  if [[ $ts_count -gt 5000 ]]; then
    log "Pruning seen_timestamps ($ts_count entries, keeping last 1000)"
    local tmp
    tmp=$(mktemp)
    jq '.seen_timestamps = (.seen_timestamps | to_entries | sort_by(.key) | .[-1000:] | from_entries)' \
      "$STATE_FILE" > "$tmp" && mv "$tmp" "$STATE_FILE"
  fi

  # Prune minute_buckets older than 10 min
  local cutoff
  cutoff=$(date -u -v-10M +%Y-%m-%dT%H:%M 2>/dev/null || date -u +%Y-%m-%dT%H:%M)
  local tmp
  tmp=$(mktemp)
  jq --arg cutoff "$cutoff" \
    '.minute_buckets = (.minute_buckets | to_entries | map(select(.key >= $cutoff)) | from_entries)' \
    "$STATE_FILE" > "$tmp" && mv "$tmp" "$STATE_FILE"
}

# ─── Main loop ────────────────────────────────────────────────────────
main() {
  init_state

  log "=== DFF Campaign Anomaly Monitor v1.0 STARTED ==="
  log "Project root: $PROJECT_ROOT"
  log "Dialer dir:   $DIALER_DIR"
  log "State file:   $STATE_FILE"
  log "Log file:     $LOG_FILE"
  log "Poll interval: ${POLL_INTERVAL}s | Fetch window: ${FETCH_WINDOW}s"
  log "Trip conditions:"
  log "  TRIP-1: >1 outbound SMS per contact in 24h"
  log "  TRIP-2: Canned ack to offer-tagged contact"
  log "  TRIP-3: >1 PDF per contact"
  log "  TRIP-4: >200 SMS/minute (normal pace: 20/min)"

  local poll_count=0

  while true; do
    poll_count=$((poll_count + 1))

    # Fetch recent logs from Railway
    local raw_logs
    raw_logs=$(cd "$DIALER_DIR" && railway logs --json --since "${FETCH_WINDOW}s" -n 500 2>&1) || {
      log "WARN: railway logs fetch failed (poll #$poll_count), retrying in ${POLL_INTERVAL}s"
      sleep "$POLL_INTERVAL"
      continue
    }

    local line_count=0
    while IFS= read -r line; do
      # Skip empty or non-JSON lines
      [[ -z "$line" ]] && continue
      [[ "$line" != "{"* ]] && continue
      line_count=$((line_count + 1))
      process_line "$line"
    done <<< "$raw_logs"

    # Periodic status log
    if (( poll_count % 10 == 0 )); then
      local sms_contacts pdf_contacts trips
      sms_contacts=$(jq '.sms_per_contact | length' "$STATE_FILE" 2>/dev/null || echo "?")
      pdf_contacts=$(jq '.pdf_per_contact | length' "$STATE_FILE" 2>/dev/null || echo "?")
      trips=$(jq '.trips_fired | length' "$STATE_FILE" 2>/dev/null || echo "?")
      log "STATUS (poll #$poll_count): $line_count lines this fetch | SMS-tracked contacts: $sms_contacts | PDF-tracked: $pdf_contacts | Trips fired: $trips"
    fi

    # Cleanup state periodically
    if (( poll_count % 20 == 0 )); then
      cleanup_state
    fi

    sleep "$POLL_INTERVAL"
  done
}

# ─── Entry ─────────────────────────────────────────────────────────────
main "$@"

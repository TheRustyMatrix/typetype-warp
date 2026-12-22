#!/bin/sh
set -u

FAILS=0
STRIKES_REQUIRED=2
CHECK_INTERVAL=120
RETRY_DELAY=20
COOLDOWN=300
MAX_ROTATIONS_PER_HOUR=3
LOG_LOOKBACK="3m"
LOG_403_THRESHOLD=6

ROTATION_TIMESTAMPS=""
LAST_SEEN_403_LINE=""

echo "WARP watchdog started (watch + server-1 403 burst, strikes=$STRIKES_REQUIRED, interval=${CHECK_INTERVAL}s, cooldown=${COOLDOWN}s, max_rotations_hr=$MAX_ROTATIONS_PER_HOUR)..."

prune_old_rotations() {
  NOW=$(date +%s)
  CUTOFF=$((NOW - 3600))
  KEPT=""
  for ts in $ROTATION_TIMESTAMPS; do
    if [ "$ts" -ge "$CUTOFF" ] 2>/dev/null; then
      KEPT="$KEPT $ts"
    fi
  done
  ROTATION_TIMESTAMPS=$(echo "$KEPT" | xargs 2>/dev/null || true)
}

rotation_count_last_hour() {
  prune_old_rotations
  if [ -z "$ROTATION_TIMESTAMPS" ]; then
    echo 0
  else
    echo "$ROTATION_TIMESTAMPS" | wc -w | tr -d ' '
  fi
}

wait_for_warp_on() {
  TRIES=0
  while [ "$TRIES" -lt 6 ]; do
    TRACE=$(docker exec typetype-warp curl -s --max-time 5 https://www.cloudflare.com/cdn-cgi/trace 2>/dev/null || true)
    if echo "$TRACE" | grep -q '^warp=on$'; then
      IP=$(echo "$TRACE" | awk -F= '/^ip=/{print $2}')
      echo "[$(date)] WARP verified: warp=on ip=${IP:-unknown}"
      return 0
    fi
    TRIES=$((TRIES + 1))
    sleep 5
  done
  echo "[$(date)] WARNING: WARP did not report warp=on within 30s after restart."
  return 1
}

while true; do
  BODY=$(curl -sS -w "\n%{http_code}" --max-time 12 \
    -x http://typetype-warp-http:8118 \
    "https://www.youtube.com/watch?v=M7lc1UVf-VE" 2>/dev/null || printf "\n000")

  HTTP_CODE=$(echo "$BODY" | tail -n1)
  BAD=0
  REASON=""

  case "$HTTP_CODE" in
    429|403|000|502|503)
      BAD=1
      REASON="watch HTTP $HTTP_CODE"
      ;;
  esac

  if [ "$BAD" = "0" ] && echo "$BODY" | grep -qiE "Sign in to confirm|confirm you.?re not a bot|LOGIN_REQUIRED|our systems have detected unusual traffic"; then
    BAD=1
    REASON="watch bot-check soft block (HTTP $HTTP_CODE)"
  fi

  # Secondary signal: broad player/token 403 bursts across distinct videoIds in server-1 logs
  SERVER_403_LINES=$(docker logs --since 5m typetype-stack-typetype-server-1 2>/dev/null \
    | grep -E 'innertube status 403 on player|innertube status 403 on search|status code 403' || true)
  SERVER_403_COUNT=$(echo "$SERVER_403_LINES" | sed '/^$/d' | wc -l | tr -d ' ')
  DISTINCT_403_VIDEOS=$(echo "$SERVER_403_LINES" | sed -n 's/.*videoId=\([^ ]*\).*/\1/p' | sort -u | sed '/^$/d' | wc -l | tr -d ' ')
  LATEST_403_LINE=$(echo "$SERVER_403_LINES" | tail -n 1)

  if [ "$BAD" = "0" ] && [ "$SERVER_403_COUNT" -ge "$LOG_403_THRESHOLD" ] && [ "$DISTINCT_403_VIDEOS" -ge 3 ] && [ -n "$LATEST_403_LINE" ] && [ "$LATEST_403_LINE" != "$LAST_SEEN_403_LINE" ]; then
    BAD=1
    REASON="server-1 broad 403 burst (${SERVER_403_COUNT} hits / ${DISTINCT_403_VIDEOS} videos in 5m)"
  fi

  if [ "$BAD" = "1" ]; then
    FAILS=$((FAILS + 1))
    echo "[$(date)] Failure $FAILS/$STRIKES_REQUIRED: $REASON"

    if [ "$FAILS" -ge "$STRIKES_REQUIRED" ]; then
      COUNT_HR=$(rotation_count_last_hour)
      if [ "$COUNT_HR" -ge "$MAX_ROTATIONS_PER_HOUR" ]; then
        echo "[$(date)] Rotation cap reached ($COUNT_HR/$MAX_ROTATIONS_PER_HOUR in last 60m). Backing off ${COOLDOWN}s to avoid thrashing (likely client/poToken/video restriction, not IP)."
        FAILS=0
        sleep "$COOLDOWN"
        continue
      fi

      echo "[$(date)] Rotating WARP only (rotation $((COUNT_HR + 1))/$MAX_ROTATIONS_PER_HOUR this hour)..."
      docker restart typetype-warp
      wait_for_warp_on || true
      docker restart typetype-warp-http
      ROTATION_TIMESTAMPS="$ROTATION_TIMESTAMPS $(date +%s)"
      if [ -n "$LATEST_403_LINE" ]; then
        LAST_SEEN_403_LINE="$LATEST_403_LINE"
      fi
      FAILS=0
      echo "[$(date)] WARP rotation complete. Cooling down ${COOLDOWN}s."
      sleep "$COOLDOWN"
      continue
    fi

    sleep "$RETRY_DELAY"
    continue
  fi

  if [ "$FAILS" -gt 0 ]; then
    echo "[$(date)] Recovered (HTTP $HTTP_CODE). Resetting failure counter."
    FAILS=0
  fi

  sleep "$CHECK_INTERVAL"
done

#!/usr/bin/env bash
# ============================================================
#  429er — Pentest Edition
#  Author  : Antigravity / karthik
#  Usage   : ./429er.sh -u <URL> [options]
# ============================================================

VERSION="1.0"
RESET=$'\033[0m'
RED=$'\033[0;31m'
GREEN=$'\033[0;32m'
YELLOW=$'\033[1;33m'
CYAN=$'\033[0;36m'
BOLD=$'\033[1m'
MAGENTA=$'\033[0;35m'

# ── Defaults ─────────────────────────────────────────────────
URL=""
METHOD="GET"
DATA=""
HEADERS=()
REQUESTS=50
CONCURRENCY=5
DELAY=0          # seconds between requests (float OK via sleep)
THRESHOLD=429    # status code considered "rate-limited"
OUTPUT_DIR="./429er_reports"
REPORT_NAME=""
VERBOSE=0
COOKIE=""
TIMEOUT=10
VARY_IPS=0       # rotate X-Forwarded-For spoofed IPs

usage(){
cat <<EOF
${BOLD}429er v${VERSION}${RESET} — Pentest Edition

${BOLD}Usage:${RESET}
  $0 -u <URL> [options]

${BOLD}Options:${RESET}
  -u  URL              Target URL (required)
  -m  METHOD           HTTP method: GET|POST|PUT|DELETE  (default: GET)
  -d  DATA             POST body data
  -H  "Header: val"    Extra header (repeatable)
  -c  COOKIE           Cookie string
  -n  NUMBER           Total requests to send       (default: 50)
  -p  PARALLEL         Concurrent requests           (default: 5)
  -s  DELAY            Seconds between batches       (default: 0)
  -t  TIMEOUT          Request timeout seconds       (default: 10)
  -x  CODE             Status code = rate-limited    (default: 429)
  -i                   Rotate X-Forwarded-For IPs (bypass attempt)
  -o  DIR              Output directory              (default: ./429er_reports)
  -r  NAME             Report filename prefix
  -v                   Verbose output
  -h                   Show this help

${BOLD}Examples:${RESET}
  $0 -u https://bank.offenso.local/api/login -m POST -d '{"user":"a","pass":"b"}' -n 100 -p 10
  $0 -u https://target.com/api/otp/verify -m POST -d 'otp=1234' -n 200 -i -v
  $0 -u https://target.com/reset-password -m POST -d 'email=test@test.com' -n 50 -H "Content-Type: application/json"
EOF
exit 0
}

# ── Arg Parsing ───────────────────────────────────────────────
while getopts "u:m:d:H:c:n:p:s:t:x:io:r:vh" opt; do
  case $opt in
    u) URL="$OPTARG" ;;
    m) METHOD="${OPTARG^^}" ;;
    d) DATA="$OPTARG" ;;
    H) HEADERS+=("$OPTARG") ;;
    c) COOKIE="$OPTARG" ;;
    n) REQUESTS="$OPTARG" ;;
    p) CONCURRENCY="$OPTARG" ;;
    s) DELAY="$OPTARG" ;;
    t) TIMEOUT="$OPTARG" ;;
    x) THRESHOLD="$OPTARG" ;;
    i) VARY_IPS=1 ;;
    o) OUTPUT_DIR="$OPTARG" ;;
    r) REPORT_NAME="$OPTARG" ;;
    v) VERBOSE=1 ;;
    h) usage ;;
    *) echo "Unknown option. Use -h for help." ; exit 1 ;;
  esac
done

[[ -z "$URL" ]] && { echo -e "${RED}[!] URL is required. Use -h for help.${RESET}"; exit 1; }

# ── Dependency check ──────────────────────────────────────────
for dep in curl jq bc; do
  command -v "$dep" &>/dev/null || { echo -e "${RED}[!] Missing dependency: $dep${RESET}"; exit 1; }
done

# ── Setup ─────────────────────────────────────────────────────
mkdir -p "$OUTPUT_DIR"
TIMESTAMP=$(date +"%Y%m%d_%H%M%S")
[[ -z "$REPORT_NAME" ]] && REPORT_NAME="429er_${TIMESTAMP}"
REPORT_TXT="${OUTPUT_DIR}/${REPORT_NAME}.txt"
REPORT_JSON="${OUTPUT_DIR}/${REPORT_NAME}.json"
RAW_LOG="${OUTPUT_DIR}/${REPORT_NAME}_raw.csv"

# Counters (computed from CSV after test)
START_EPOCH=$(date +%s%N)

echo "req_num,status_code,response_time_ms,ip_header,timestamp" > "$RAW_LOG"

# ── Banner ────────────────────────────────────────────────────
banner(){
echo -e "${CYAN}${BOLD}"
cat <<'BANNER'
 _  _   ____   ___             
| || | |___ \ / _ \  ___ _ __  
| || |_  __) | (_) |/ _ \ '__| 
|__   _|/ __/ \__, |  __/ |    
   |_| |_____|  /_/ \___|_|    
     Pentest Edition v1.0
BANNER
echo -e "${RESET}"
}

# ── Random IP generator ───────────────────────────────────────
rand_ip(){
  echo "$((RANDOM%223+1)).$((RANDOM%255)).$((RANDOM%255)).$((RANDOM%254+1))"
}

# ── Single request ────────────────────────────────────────────
send_request(){
  local req_num=$1
  local spoof_ip=""
  [[ $VARY_IPS -eq 1 ]] && spoof_ip=$(rand_ip)

  # Build curl args
  local curl_args=(-s -o /dev/null -w "%{http_code} %{time_total}" --max-time "$TIMEOUT" -X "$METHOD")

  for h in "${HEADERS[@]}"; do
    curl_args+=(-H "$h")
  done

  [[ -n "$COOKIE" ]] && curl_args+=(-H "Cookie: $COOKIE")
  [[ -n "$DATA" ]]   && curl_args+=(-d "$DATA")
  [[ -n "$spoof_ip" ]] && curl_args+=(-H "X-Forwarded-For: $spoof_ip" -H "X-Real-IP: $spoof_ip")

  local result
  result=$(curl "${curl_args[@]}" "$URL" 2>/dev/null)
  local status
  status=$(echo "$result" | awk '{print $1}')
  local time_s
  time_s=$(echo "$result" | awk '{print $2}')
  local time_ms
  time_ms=$(echo "$time_s * 1000" | bc | cut -d'.' -f1)
  local ts
  ts=$(date +"%Y-%m-%dT%H:%M:%S")

  # Write result to CSV (flock for concurrent safety)
  (
    flock 200
    echo "${req_num},${status},${time_ms},${spoof_ip:-N/A},${ts}" >> "$RAW_LOG"
  ) 200>/tmp/429er_lock.$$

  [[ $VERBOSE -eq 1 ]] && echo -e "  [${req_num}] ${CYAN}${status}${RESET}  ${time_ms}ms  ${spoof_ip:-}"
}
export -f send_request rand_ip
export URL METHOD DATA COOKIE TIMEOUT THRESHOLD VARY_IPS RAW_LOG VERBOSE
export RESET CYAN RED GREEN

# ── Main loop ─────────────────────────────────────────────────
run_test(){
  echo -e "\n${BOLD}${CYAN}[*] Starting rate limit test${RESET}"
  echo -e "    Target     : ${BOLD}${URL}${RESET}"
  echo -e "    Method     : $METHOD"
  echo -e "    Requests   : $REQUESTS  (${CONCURRENCY} parallel)"
  echo -e "    Rate Code  : $THRESHOLD"
  [[ $VARY_IPS -eq 1 ]] && echo -e "    IP Rotate  : ${YELLOW}ENABLED${RESET}"
  echo -e "    Delay      : ${DELAY}s between batches\n"

  local batch=0
  local i=0
  local pids=()

  while (( i < REQUESTS )); do
    pids=()
    for (( j=0; j<CONCURRENCY && i<REQUESTS; j++, i++ )); do
      send_request $((i+1)) &
      pids+=($!)
    done
    wait "${pids[@]}"
    batch=$((batch+1))
    [[ $VERBOSE -eq 0 ]] && printf "\r  ${CYAN}Progress: %d / %d requests sent${RESET}" "$i" "$REQUESTS"
    [[ $(echo "$DELAY > 0" | bc) -eq 1 ]] && sleep "$DELAY"
  done
  echo ""
}

# ── Compute stats from CSV ───────────────────────────────────
compute_stats(){
  # skip header line; fields: req_num,status,time_ms,ip,ts
  TOTAL_SENT=0; RATE_LIMITED=0; SUCCESS=0; ERRORS=0
  TOTAL_TIME=0; MIN_TIME=9999; MAX_TIME=0
  FIRST_BLOCK_REQ=""; FIRST_BLOCK_AT=""
  declare -gA STATUS_COUNTS=()

  while IFS=',' read -r req_num status time_ms ip ts; do
    [[ "$req_num" == "req_num" ]] && continue   # skip header
    TOTAL_SENT=$(( TOTAL_SENT + 1 ))
    STATUS_COUNTS["$status"]=$(( ${STATUS_COUNTS["$status"]:-0} + 1 ))

    if [[ "$status" == "$THRESHOLD" || "$status" == "503" || "$status" == "509" ]]; then
      RATE_LIMITED=$(( RATE_LIMITED + 1 ))
      if [[ -z "$FIRST_BLOCK_REQ" ]]; then
        FIRST_BLOCK_REQ="$req_num"
        FIRST_BLOCK_AT="$ts"
      fi
    elif [[ "$status" =~ ^2 ]]; then
      SUCCESS=$(( SUCCESS + 1 ))
    elif [[ "$status" == "000" ]]; then
      ERRORS=$(( ERRORS + 1 ))
    fi

    time_ms=${time_ms:-0}
    (( time_ms < MIN_TIME )) && MIN_TIME=$time_ms
    (( time_ms > MAX_TIME )) && MAX_TIME=$time_ms
    TOTAL_TIME=$(( TOTAL_TIME + time_ms ))
  done < "$RAW_LOG"
}

# ── Analysis ──────────────────────────────────────────────────
analyze(){
  compute_stats

  END_EPOCH=$(date +%s%N)
  ELAPSED_MS=$(( (END_EPOCH - START_EPOCH) / 1000000 ))
  AVG_TIME=0
  [[ $TOTAL_SENT -gt 0 ]] && AVG_TIME=$(( TOTAL_TIME / TOTAL_SENT ))

  block_pct=0
  [[ $TOTAL_SENT -gt 0 ]] && block_pct=$(echo "scale=1; $RATE_LIMITED * 100 / $TOTAL_SENT" | bc)

  # Determine verdict
  VERDICT=""
  SEVERITY=""
  CVSS=""
  OWASP=""

  if [[ $RATE_LIMITED -eq 0 ]]; then
    VERDICT="MISSING — No rate limiting detected"
    SEVERITY="HIGH"
    CVSS="7.5"
    OWASP="API4:2023 - Unrestricted Resource Consumption"
  elif [[ $FIRST_BLOCK_REQ -gt 20 ]]; then
    VERDICT="WEAK — Rate limiting triggered late (req #${FIRST_BLOCK_REQ})"
    SEVERITY="MEDIUM"
    CVSS="5.3"
    OWASP="API4:2023 - Unrestricted Resource Consumption"
  else
    VERDICT="PRESENT — Rate limiting detected at req #${FIRST_BLOCK_REQ}"
    SEVERITY="INFO"
    CVSS="N/A"
    OWASP="N/A"
  fi

  # Bypass verdict
  BYPASS_VERDICT="Not tested"
  if [[ $VARY_IPS -eq 1 ]]; then
    if [[ $RATE_LIMITED -gt 0 ]]; then
      BYPASS_VERDICT="IP rotation did NOT bypass rate limiting"
    else
      BYPASS_VERDICT="POSSIBLE — IP rotation may have bypassed rate limiting"
    fi
  fi
}

# ── Pentest Report ────────────────────────────────────────────
generate_report(){
  local status_summary=""
  for code in $(echo "${!STATUS_COUNTS[@]}" | tr ' ' '\n' | sort); do
    status_summary+="    HTTP ${code}: ${STATUS_COUNTS[$code]} responses\n"
  done

  cat > "$REPORT_TXT" <<REPORT
================================================================================
              PENETRATION TEST FINDING — RATE LIMITING ASSESSMENT
================================================================================
  Tool       : 429er v${VERSION}
  Date       : $(date "+%Y-%m-%d %H:%M:%S %Z")
  Tester     : $(whoami)@$(hostname)
  Target     : ${URL}
  Method     : ${METHOD}
--------------------------------------------------------------------------------

┌─────────────────────────────────────────────────────────────────────────────┐
│  FINDING SUMMARY                                                            │
├─────────────────────────────────────────────────────────────────────────────┤
│  Verdict   : ${VERDICT}
│  Severity  : ${SEVERITY}
│  CVSS v3.1 : ${CVSS}
│  OWASP     : ${OWASP}
└─────────────────────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────────────────────┐
│  TEST PARAMETERS                                                            │
├─────────────────────────────────────────────────────────────────────────────┤
│  Total Requests Sent  : ${REQUESTS}
│  Concurrency          : ${CONCURRENCY} parallel workers
│  Delay Between Batches: ${DELAY}s
│  Rate-Limit HTTP Code : ${THRESHOLD}
│  IP Rotation          : $([ $VARY_IPS -eq 1 ] && echo 'Enabled (X-Forwarded-For)' || echo 'Disabled')
│  Request Timeout      : ${TIMEOUT}s
└─────────────────────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────────────────────┐
│  TEST RESULTS                                                               │
├─────────────────────────────────────────────────────────────────────────────┤
│  Requests Sent        : ${TOTAL_SENT}
│  2xx Successful       : ${SUCCESS}
│  Rate-Limited (${THRESHOLD})   : ${RATE_LIMITED}  (${block_pct}%)
│  Connection Errors    : ${ERRORS}
│  First Block At       : Req #${FIRST_BLOCK_REQ:-N/A}  [${FIRST_BLOCK_AT:-N/A}]
│  Total Test Duration  : ${ELAPSED_MS}ms
│  Avg Response Time    : ${AVG_TIME}ms
│  Min Response Time    : ${MIN_TIME}ms
│  Max Response Time    : ${MAX_TIME}ms
└─────────────────────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────────────────────┐
│  HTTP STATUS CODE BREAKDOWN                                                 │
├─────────────────────────────────────────────────────────────────────────────┤
$(printf "%b" "$status_summary")└─────────────────────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────────────────────┐
│  BYPASS ATTEMPT                                                             │
├─────────────────────────────────────────────────────────────────────────────┤
│  ${BYPASS_VERDICT}
└─────────────────────────────────────────────────────────────────────────────┘

┌─────────────────────────────────────────────────────────────────────────────┐
│  VULNERABILITY DESCRIPTION                                                  │
└─────────────────────────────────────────────────────────────────────────────┘

The target endpoint "${URL}" was tested for rate limiting controls using
${REQUESTS} HTTP ${METHOD} requests sent at ${CONCURRENCY} concurrent connections.

$(if [[ $RATE_LIMITED -eq 0 ]]; then
echo "The server returned HTTP 2xx (success) responses for ALL ${TOTAL_SENT} requests without
ever returning a ${THRESHOLD} or equivalent throttling response. This confirms the
absence of server-side rate limiting on this endpoint."
elif [[ $FIRST_BLOCK_REQ -gt 20 ]]; then
echo "The server began throttling only after request #${FIRST_BLOCK_REQ}, indicating a weak
or permissive rate-limiting threshold. An attacker can execute ${FIRST_BLOCK_REQ} free
attempts before any restriction is applied, which is sufficient for credential
stuffing, OTP brute-force, or enumeration attacks."
else
echo "Rate limiting was detected after request #${FIRST_BLOCK_REQ}. The control appears
to be functioning. Further testing with bypass techniques (header manipulation,
IP rotation) is recommended."
fi)

┌─────────────────────────────────────────────────────────────────────────────┐
│  IMPACT                                                                     │
└─────────────────────────────────────────────────────────────────────────────┘

$(if [[ "$SEVERITY" == "HIGH" ]]; then
cat <<'IMPACT'
  • Credential Brute-Force / Stuffing — unlimited login attempts
  • OTP / 2FA Bypass — enumerate all possible codes without lockout
  • Account Enumeration — rapid username/email discovery
  • Resource Exhaustion (DoS) — server overload via mass requests
  • Automated Scraping — unrestricted data harvesting
IMPACT
elif [[ "$SEVERITY" == "MEDIUM" ]]; then
cat <<'IMPACT'
  • Partial brute-force window before throttle activates
  • OTP brute-force feasible within the unthrottled window
  • Attacker can rotate IPs or slow-walk to avoid detection
IMPACT
else
echo "  Rate limiting appears to be functioning as expected."
fi)

┌─────────────────────────────────────────────────────────────────────────────┐
│  PROOF OF CONCEPT (PoC)                                                     │
└─────────────────────────────────────────────────────────────────────────────┘

  Command used:
  $ ./429er.sh -u "${URL}" -m ${METHOD} \
      -n ${REQUESTS} -p ${CONCURRENCY} $([ $VARY_IPS -eq 1 ] && echo '-i') \
      $([ -n "$DATA" ] && echo "-d '${DATA}'")

  Evidence: See raw CSV log → ${RAW_LOG}

  Replication with curl:
  for i in \$(seq 1 ${REQUESTS}); do
    curl -s -o /dev/null -w "Req \$i: %{http_code}\\n" -X ${METHOD} \
    $([ -n "$DATA" ] && echo "-d '${DATA}' ") \
    "${URL}"
  done

┌─────────────────────────────────────────────────────────────────────────────┐
│  RECOMMENDATIONS                                                            │
└─────────────────────────────────────────────────────────────────────────────┘

$(if [[ "$SEVERITY" != "INFO" ]]; then
cat <<'RECO'
  1. Implement server-side rate limiting on ALL sensitive endpoints:
       - Login / Authentication   → max 5 attempts / 15 min per IP+account
       - OTP / 2FA verification   → max 3 attempts, then lockout
       - Password reset           → max 3 requests / hour per email
       - Account registration     → CAPTCHA + IP-based throttle

  2. Return HTTP 429 Too Many Requests with Retry-After header.

  3. Use exponential back-off: double the lockout window per failed attempt.

  4. Rate-limit by MULTIPLE factors simultaneously:
       - Source IP address
       - User account identifier
       - Device fingerprint / session token

  5. Consider a Web Application Firewall (WAF) with automated bot detection.

  6. Do NOT rely solely on IP-based limiting — use account-level controls
     to prevent bypass via proxy/IP rotation.

  7. Implement alerting for threshold breach events (SIEM integration).

  8. Test rate limits regularly as part of the CI/CD security pipeline.
RECO
else
echo "  Rate limiting is present. Ensure bypass vectors (header spoofing, distributed
  IPs, slow-rate attacks) are also tested and mitigated."
fi)

┌─────────────────────────────────────────────────────────────────────────────┐
│  REFERENCES                                                                 │
└─────────────────────────────────────────────────────────────────────────────┘

  • OWASP API Security Top 10 — API4:2023 Unrestricted Resource Consumption
    https://owasp.org/API-Security/editions/2023/en/0xa4-unrestricted-resource-consumption/
  • CWE-307: Improper Restriction of Excessive Authentication Attempts
    https://cwe.mitre.org/data/definitions/307.html
  • CWE-770: Allocation of Resources Without Limits or Throttling
    https://cwe.mitre.org/data/definitions/770.html
  • RFC 6585 — HTTP 429 Too Many Requests
    https://tools.ietf.org/html/rfc6585
  • NIST SP 800-63B — Digital Identity Guidelines (§ 5.2.2 — Throttling)
    https://pages.nist.gov/800-63-3/sp800-63b.html

================================================================================
  Raw CSV Log  : ${RAW_LOG}
  JSON Report  : ${REPORT_JSON}
  Text Report  : ${REPORT_TXT}
  Generated by : 429er v${VERSION} — $(date)
================================================================================
REPORT

  # JSON report
  jq -n \
    --arg url "$URL" \
    --arg method "$METHOD" \
    --arg date "$(date -u +"%Y-%m-%dT%H:%M:%SZ")" \
    --arg verdict "$VERDICT" \
    --arg severity "$SEVERITY" \
    --arg cvss "$CVSS" \
    --arg owasp "$OWASP" \
    --argjson total "$TOTAL_SENT" \
    --argjson success "$SUCCESS" \
    --argjson blocked "$RATE_LIMITED" \
    --argjson errors "$ERRORS" \
    --argjson first_block "${FIRST_BLOCK_REQ:-0}" \
    --arg first_block_ts "${FIRST_BLOCK_AT:-N/A}" \
    --argjson avg_ms "$AVG_TIME" \
    --argjson min_ms "$MIN_TIME" \
    --argjson max_ms "$MAX_TIME" \
    --argjson elapsed "$ELAPSED_MS" \
    --arg bypass "$BYPASS_VERDICT" \
    --arg raw_log "$RAW_LOG" \
    '{
      tool: "429er",
      version: "'"$VERSION"'",
      date: $date,
      target: { url: $url, method: $method },
      finding: {
        verdict: $verdict,
        severity: $severity,
        cvss_v3: $cvss,
        owasp: $owasp
      },
      results: {
        total_sent: $total,
        successful_2xx: $success,
        rate_limited: $blocked,
        connection_errors: $errors,
        first_block_request: $first_block,
        first_block_timestamp: $first_block_ts,
        response_times_ms: { avg: $avg_ms, min: $min_ms, max: $max_ms },
        total_duration_ms: $elapsed
      },
      bypass_attempt: $bypass,
      raw_log: $raw_log
    }' > "$REPORT_JSON"
}

# ── Terminal Summary ──────────────────────────────────────────
print_summary(){
  echo ""
  echo -e "${BOLD}══════════════════════════════════════════════════════${RESET}"
  echo -e "${BOLD}  RATE LIMIT TEST SUMMARY${RESET}"
  echo -e "${BOLD}══════════════════════════════════════════════════════${RESET}"
  echo -e "  Target     : ${CYAN}${URL}${RESET}"
  echo -e "  Requests   : ${TOTAL_SENT} sent"
  echo -e "  2xx OK     : ${GREEN}${SUCCESS}${RESET}"
  echo -e "  Blocked    : $([ $RATE_LIMITED -gt 0 ] && echo "${YELLOW}${RATE_LIMITED}${RESET}" || echo "${RED}0${RESET}")"
  echo -e "  Errors     : ${ERRORS}"
  echo -e "  First Block: Req #${FIRST_BLOCK_REQ:-N/A}"
  echo ""

  case "$SEVERITY" in
    HIGH)   echo -e "  ${BOLD}${RED}[!] VERDICT: ${VERDICT}${RESET}" ;;
    MEDIUM) echo -e "  ${BOLD}${YELLOW}[!] VERDICT: ${VERDICT}${RESET}" ;;
    INFO)   echo -e "  ${BOLD}${GREEN}[+] VERDICT: ${VERDICT}${RESET}" ;;
  esac

  echo ""
  echo -e "  ${BOLD}Reports saved:${RESET}"
  echo -e "    ${CYAN}Text  :${RESET} ${REPORT_TXT}"
  echo -e "    ${CYAN}JSON  :${RESET} ${REPORT_JSON}"
  echo -e "    ${CYAN}CSV   :${RESET} ${RAW_LOG}"
  echo -e "${BOLD}══════════════════════════════════════════════════════${RESET}"
}

# ── Entry Point ───────────────────────────────────────────────
banner
run_test
analyze
generate_report
print_summary

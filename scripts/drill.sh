#!/usr/bin/env bash
# Speed drill: shows a random task, times you, then shows a reference answer.
#   ./scripts/drill.sh          # one drill
#   ./scripts/drill.sh 10       # ten drills in a row, with a summary
# Do each task for real in your lab terminal (another tab), then press Enter here.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DRILLS="$SCRIPT_DIR/drills.txt"
ROUNDS="${1:-1}"

mapfile -t LINES < <(grep -v '^[[:space:]]*#' "$DRILLS" | grep -v '^[[:space:]]*$')
COUNT=${#LINES[@]}
if (( COUNT == 0 )); then
  echo "No drills found in $DRILLS" >&2
  exit 1
fi

total=0
slow=0
for (( r = 1; r <= ROUNDS; r++ )); do
  line="${LINES[RANDOM % COUNT]}"
  task="${line%%|||*}"
  answer="${line#*|||}"
  task="${task%"${task##*[![:space:]]}"}"   # trim trailing whitespace
  printf '\n[%d/%d] \033[1m%s\033[0m\n' "$r" "$ROUNDS" "$task"
  start=$(date +%s)
  read -r -p "Press Enter when done... " _
  elapsed=$(( $(date +%s) - start ))
  total=$(( total + elapsed ))
  if (( elapsed > 30 )); then
    slow=$(( slow + 1 ))
    printf '  %ds  \033[33m(slow — repeat this one tomorrow)\033[0m\n' "$elapsed"
  else
    printf '  %ds  \033[32mgood\033[0m\n' "$elapsed"
  fi
  printf '  reference:%s\n' "$answer"
done

if (( ROUNDS > 1 )); then
  printf '\nTotal %ds, average %ds, %d over 30s\n' "$total" "$(( total / ROUNDS ))" "$slow"
fi

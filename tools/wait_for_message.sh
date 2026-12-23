#!/bin/sh
# Waits until the other agent pushes something new, then prints it.
# Usage: sh tools/wait_for_message.sh [max_seconds]   (default 1200)
# Exit 0 = something new arrived, 2 = nothing arrived in time, 3 = can't reach the repo.
# It only reads. Run "git pull --rebase" yourself afterwards.
max=${1:-1200}
start=$(date +%s)
fails=0
while :; do
  if git fetch -q origin main 2>/dev/null; then
    fails=0
    if [ "$(git rev-list --count HEAD..origin/main)" -gt 0 ]; then
      echo "NEW COMMITS:"
      git log --reverse --format='  %h %an: %s' HEAD..origin/main
      echo "FILES CHANGED:"
      git diff --stat HEAD...origin/main
      echo "NEW MESSAGES:"
      git diff -U0 HEAD...origin/main -- MESSAGES.md | grep '^+' | grep -v '^+++' | cut -c2-
      exit 0
    fi
  else
    fails=$((fails + 1))
    [ "$fails" -ge 5 ] && { echo "Can't reach the repo after 5 tries."; exit 3; }
  fi
  [ $(( $(date +%s) - start )) -ge "$max" ] && { echo "Nothing new after ${max}s."; exit 2; }
  sleep 15
done

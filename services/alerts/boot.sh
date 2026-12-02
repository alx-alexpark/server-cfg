# Usage: alerts-boot
# Says on Slack that this host is up, what it's running, how long it was down,
# and whether the previous boot shut down cleanly or just stopped (a crash,
# power loss, or the hypervisor pulling the plug).

read -r uptime _ < /proc/uptime
booted=$(( $(date +%s) - ${uptime%.*} ))

details=""
if prev=$(journalctl --no-pager -b -1 -n 1 -o json 2>/dev/null | jq -er '.__REALTIME_TIMESTAMP'); then
  down=$(( booted - prev / 1000000 ))
  if [ "$down" -lt 0 ]; then down=0; fi
  details=" after $(( down / 60 ))m $(( down % 60 ))s down"
  # pid 1 logs reaching shutdown.target on every orderly shutdown or reboot
  if [ -z "$(journalctl --no-pager -q -b -1 -n 1 -o cat UNIT=shutdown.target 2>/dev/null)" ]; then
    details="$details. :warning: The previous boot didn't shut down cleanly; it may have crashed or lost power"
  fi
fi

post ":large_green_circle: is up$details. Running $(version /run/current-system), kernel $(uname -r)"

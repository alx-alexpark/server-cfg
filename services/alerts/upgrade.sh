# Usage: alerts-upgrade success|failure
# Runs right after each nixos-upgrade (system.autoUpgrade), from its OnSuccess=
# or OnFailure=, and says on Slack how it went. $BEFORE_FILE holds the system
# profile from before the run, written by nixos-upgrade's ExecStartPre.

result=$1
profile=$(readlink -f /nix/var/nix/profiles/system)
running=$(readlink -f /run/current-system)
before=$(cat "$BEFORE_FILE" 2>/dev/null || true)

if [ "$result" = failure ]; then
  invocation=$(systemctl show -p InvocationID --value nixos-upgrade.service)
  log=$(journalctl --no-pager -o cat -n 20 _SYSTEMD_INVOCATION_ID="$invocation" 2>&1 || true)
  post ":x: auto-update failed; still running $(version "$running")
\`\`\`
$log
\`\`\`"
  exit
fi

if [ -z "$before" ] || [ "$before" = "$profile" ]; then
  post ":white_check_mark: auto-update ran; already up to date on $(version "$profile")"
  exit
fi

was=""
if [ -e "$before" ]; then
  was=" (was $(version "$before"))"
fi

if [ -e /run/systemd/shutdown/scheduled ]; then
  post ":arrows_counterclockwise: auto-update installed $(version "$profile")$was; rebooting in a minute for the new kernel"
elif [ "$running" = "$profile" ]; then
  post ":white_check_mark: auto-update switched to $(version "$profile")$was"
else
  post ":hourglass: auto-update built $(version "$profile")$was, but it needs a reboot and this run was outside the reboot window; still on $(version "$running") until the next one"
fi

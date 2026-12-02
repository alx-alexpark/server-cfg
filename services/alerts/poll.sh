# Usage: alerts-poll [MOUNT_UNIT...]
# Every few minutes: posts to Slack when something goes wrong on this host, once
# when it starts and once when it clears. Checks for failed systemd units (all
# but $EXCLUDE_UNITS, which report on their own), local filesystems at 90% or
# more, listed mounts that aren't active, Tailscale not connected (when
# $CHECK_TAILSCALE is 1), and a system whose nixpkgs is $STALE_DAYS days old or
# more, which means flake.lock updates or upgrades have stopped.

state=$STATE_DIRECTORY/problems
touch "$state"

# Each problem is one line, "key<TAB>message"
{
  systemctl list-units --failed --plain --no-legend --full \
    | awk -v skip=" $EXCLUDE_UNITS " 'index(skip, " " $1 " ") == 0 { print "unit:" $1 "\t" $1 " failed" }'

  df -P --local -x tmpfs -x devtmpfs -x overlay -x squashfs -x efivarfs 2>/dev/null \
    | awk 'NR > 1 { pct = $5; sub("%", "", pct); if (pct + 0 >= 90) print "disk:" $6 "\t" $6 " is " $5 " full" }' \
    || true

  for unit in "$@"; do
    systemctl is-active --quiet "$unit" || printf 'mount:%s\t%s is not mounted\n' "$unit" "$unit"
  done

  if [ "$CHECK_TAILSCALE" = 1 ]; then
    if ! ts=$(tailscale status --json 2>/dev/null | jq -r .BackendState); then
      printf 'tailscale\tTailscale isn'"'"'t answering\n'
    elif [ "$ts" != Running ]; then
      printf 'tailscale\tTailscale is %s, not connected\n' "$ts"
    fi
  fi

  # 27.05.20261129.d947996: the third field is the nixpkgs commit's date
  nixpkgs_date=$(cut -d. -f3 < /nix/var/nix/profiles/system/nixos-version)
  if [[ $nixpkgs_date =~ ^[0-9]{8}$ ]]; then
    age=$(( ($(date +%s) - $(date -d "$nixpkgs_date" +%s)) / 86400 ))
    if [ "$age" -ge "$STALE_DAYS" ]; then
      printf 'stale\tnixpkgs on this host is %s days old (%s); check the Update flake.lock workflow and nixos-upgrade\n' "$age" "$nixpkgs_date"
    fi
  fi
} | sort -u -t $'\t' -k1,1 > "$work/now"

cut -f1 "$state" | sort > "$work/before.keys"
cut -f1 "$work/now" | sort > "$work/now.keys"

status=0
while IFS= read -r key; do
  msg=$(awk -F '\t' -v k="$key" '$1 == k { print $2; exit }' "$work/now")
  post ":rotating_light: $msg" || status=1
done < <(comm -13 "$work/before.keys" "$work/now.keys")

while IFS= read -r key; do
  msg=$(awk -F '\t' -v k="$key" '$1 == k { print $2; exit }' "$state")
  post ":white_check_mark: resolved: $msg" || status=1
done < <(comm -23 "$work/before.keys" "$work/now.keys")

# Only remember what was said if every post went through; otherwise the next
# run tries again
if [ "$status" = 0 ]; then
  cp "$work/now" "$state"
fi
exit "$status"

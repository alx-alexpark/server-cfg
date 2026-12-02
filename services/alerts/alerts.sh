# Usage: alerts HOSTNAME [MOUNT_UNIT...]
# Posts to Slack when something goes wrong on this host, once when it starts and
# once when it clears: a failed systemd unit (nixos-upgrade, backups, any
# service), a local filesystem 90% full, or a listed mount that isn't active.

host=$1
shift
state=$STATE_DIRECTORY/problems
touch "$state"

# curl reads the webhook URL from a private file instead of its arguments, so it
# never shows up in the process list
umask 077
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
printf 'url = "%s"\n' "$(tr -d '[:space:]' < "$CREDENTIALS_DIRECTORY/slack-webhook")" > "$work/curl"

post() {
  jq -n --arg text "$host: $1" '{text: $text}' \
    | curl -fsS --max-time 30 -K "$work/curl" -H 'Content-Type: application/json' --data-binary @- >/dev/null
}

# Each problem is one line, "key<TAB>message"
{
  systemctl list-units --failed --plain --no-legend --full \
    | awk -v self="$SELF_UNIT" '$1 != self { print "unit:" $1 "\t" $1 " failed" }'

  df -P --local -x tmpfs -x devtmpfs -x overlay -x squashfs -x efivarfs 2>/dev/null \
    | awk 'NR > 1 { pct = $5; sub("%", "", pct); if (pct + 0 >= 90) print "disk:" $6 "\t" $6 " is " $5 " full" }' \
    || true

  for unit in "$@"; do
    systemctl is-active --quiet "$unit" || printf 'mount:%s\t%s is not mounted\n' "$unit" "$unit"
  done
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

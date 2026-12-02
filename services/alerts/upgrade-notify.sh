# Usage: upgrade-notify HOSTNAME
# Runs after each successful nightly upgrade (nixos-upgrade.service) and tells
# Slack what it did. A failed upgrade is reported by alerts.sh instead.

host=$1
state=$STATE_DIRECTORY/last-system

umask 077
curl_config=$(mktemp)
trap 'rm -f "$curl_config"' EXIT
printf 'url = "%s"\n' "$(tr -d '[:space:]' < "$CREDENTIALS_DIRECTORY/slack-webhook")" > "$curl_config"

# The system the upgrade built; it's only running after the reboot, if one is needed
system=$(readlink -f /nix/var/nix/profiles/system)
version=$(cat "$system/nixos-version")

if [ "$(cat "$state" 2>/dev/null || true)" = "$system" ]; then
  text="$host: nightly upgrade ran, nothing new (NixOS $version)"
else
  text="$host: nightly upgrade installed a new system (NixOS $version)"
fi
# nixos-upgrade schedules a reboot a minute out when the kernel or initrd changed
if [ -e /run/systemd/shutdown/scheduled ]; then
  text="$text; rebooting in a minute to finish"
fi

jq -n --arg text ":arrows_counterclockwise: $text" '{text: $text}' \
  | curl -fsS --max-time 30 -K "$curl_config" -H 'Content-Type: application/json' --data-binary @- >/dev/null
printf '%s\n' "$system" > "$state"

# Shared by the alert scripts (prepended to each by default.nix): `post TEXT`
# sends TEXT to Slack, prefixed with this host's name ($HOST), and `version PATH`
# describes the NixOS system at PATH.

# curl reads the webhook URL from a private file instead of its arguments, so it
# never shows up in the process list
umask 077
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
printf 'url = "%s"\n' "$(tr -d '[:space:]' < "$CREDENTIALS_DIRECTORY/slack-webhook")" > "$work/curl"

post() {
  jq -n --arg text "*$HOST* $1" '{text: $text}' \
    | curl -fsS --max-time 30 --retry 3 --retry-all-errors -K "$work/curl" \
      -H 'Content-Type: application/json' --data-binary @- >/dev/null
}

# "NixOS 27.05.20261129.d947996, config 1a2b3c4"
# shellcheck disable=SC2329 # not every script uses it
version() {
  "$1/sw/bin/nixos-version" --json \
    | jq -r '"NixOS \(.nixosVersion)" + (if .configurationRevision then ", config \(.configurationRevision[0:7])" else "" end)'
}

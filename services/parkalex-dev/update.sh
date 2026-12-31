#!/usr/bin/env bash
# Moves parkalex.dev to the newest commit of parkalex.dev-ng, and updates the hash of
# its yarn packages to match. The daily update runs this; run it by hand to get a
# commit sooner:
#   services/parkalex-dev/update.sh
set -euo pipefail
cd "$(dirname "$0")/../.."
export NIX_CONFIG="${NIX_CONFIG:-}
extra-experimental-features = nix-command flakes"

nix flake update parkalex-dev

rev=$(jq -re '.nodes["parkalex-dev"].locked.rev' flake.lock)
src=$(nix flake prefetch --json "github:alx-alexpark/parkalex.dev-ng/$rev" | jq -re .storePath)
hash=$(nix run --inputs-from . nixpkgs#prefetch-yarn-deps -- "$src/yarn.lock" | grep -xE '[0-9a-z]{52}')
hash=$(nix hash convert --hash-algo sha256 --to sri "$hash")

package=services/parkalex-dev/package.nix
hash=$hash perl -pi -e 's/^( *hash = ")sha256-[^"]*/$1$ENV{hash}/' "$package"
grep -qF "hash = \"$hash\";" "$package"
echo "parkalex.dev is at ${rev:0:7}, yarn packages $hash"

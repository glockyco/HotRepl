#!/usr/bin/env bash
set -euo pipefail

# Writes the release hashes for the Bun version in package.json's packageManager into
# nix/bun-bin.nix. Needs nix, jq and perl.

cd "$(git rev-parse --show-toplevel)"

version="$(jq -r '.packageManager | ltrimstr("bun@")' package.json)"

for artifact in bun-darwin-aarch64 bun-darwin-x64 bun-linux-aarch64 bun-linux-x64; do
  url="https://github.com/oven-sh/bun/releases/download/bun-v${version}/${artifact}.zip"
  hash="$(nix store prefetch-file --json "$url" | jq -r .hash)"
  ARTIFACT="$artifact" HASH="$hash" perl -0pi -e \
    's/(directory = "\Q$ENV{ARTIFACT}\E";\s*hash = ")[^"]+/$1$ENV{HASH}/' nix/bun-bin.nix
  grep -qF "$hash" nix/bun-bin.nix || {
    echo "error: no hash entry for ${artifact} in nix/bun-bin.nix" >&2
    exit 1
  }
done

echo "nix/bun-bin.nix holds the hashes for Bun ${version}"

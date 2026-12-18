#!/bin/bash
set -euo pipefail
umask 077
here="$(cd "$(dirname "$0")" && pwd)"
dest="$HOME/Library/Application Support/kyuob ACE/models"
mkdir -p "$dest"
cd "$dest"
while read -r hash model; do
  [[ ! -e "$model" ]] || continue
  echo "Downloading $model"
  curl -q -fsSL --proto '=https' --proto-redir '=https' --retry 3 -C - --connect-timeout 30 --speed-limit 1024 --speed-time 90 -o "$model.part" "https://huggingface.co/Serveurperso/ACE-Step-1.5-GGUF/resolve/666ac70204440867d8c01ba4b119cc79c95b370a/$model"
  echo "$hash  $model.part" | shasum -a 256 -c -
  mv -n "$model.part" "$model"
done < "$here/models.sha256"
shasum -a 256 -c "$here/models.sha256"

#!/bin/bash
set -euo pipefail
umask 077
[[ "$(uname -m)" = arm64 && "$(uname -s)" = Darwin ]] || { echo "Apple Silicon Mac required"; exit 1; }
base="$(cd "$(dirname "$0")" && pwd)"
dest="$HOME/Library/Application Support/kyuob ACE"
rev=dea01b490beb0a58dfd6d4b8d37bfb8392236176
mkdir -p "$dest/bin"
temp="$(mktemp -d "$dest/.compile.XXXXXX")"
trap 'rm -rf "$temp"' EXIT
git -C "$temp" init -q
git -C "$temp" remote add origin https://github.com/ServeurpersoCom/acestep.cpp.git
git -C "$temp" fetch --depth=1 origin "$rev"
git -C "$temp" checkout --detach "$rev"
git -C "$temp" submodule update --init --depth 1
test "$(git -C "$temp/ggml" rev-parse HEAD)" = 9b044a1dabb929ba14444fab3fdff5ddebe067ee
cmake -S "$temp" -B "$temp/build" -DCMAKE_BUILD_TYPE=Release -DBUILD_SHARED_LIBS=OFF -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON -DGGML_NATIVE=ON -DGGML_OPENMP=OFF
cmake --build "$temp/build" --target ace-synth ace-lm -j4
bash "$base/models.sh"
install -m 700 "$temp/build/ace-lm" "$dest/bin/ace-lm"
install -m 700 "$temp/build/ace-synth" "$dest/bin/ace-synth"
install -m 600 "$temp/LICENSE" "$dest/LICENSE"
install -m 600 "$temp/ggml/LICENSE" "$dest/LICENSE-ggml"
cp "$base/models.sha256" "$dest/"
echo "$rev" > "$dest/revision"
codesign --verify --strict "$dest/bin/ace-synth"
codesign --verify --strict "$dest/bin/ace-lm"
echo 'ACE-Step 1.5 installed'

#!/usr/bin/env bash
# Build a fixture distribution site under test/tmp/site.
#
# The platform triple is computed with the same function the plugin uses, so the
# fixtures are correct on whatever machine runs them — an arm64 Mac and an x86_64
# CI runner both get an archive they can actually install.
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$here/../lib/utils.bash"

root="$here/tmp"
site="$root/site/spec-tools"
rm -rf "$root"
mkdir -p "$site"

plat="$(platform)"

make_archive() {
  local version="$1" dir
  dir="$(mktemp -d)"
  cat > "$dir/spec-tools" <<EOF
#!/bin/sh
echo "spec-tools $version"
EOF
  chmod +x "$dir/spec-tools"
  mkdir -p "$site/$version"
  tar -czf "$site/$version/spec-tools-$version-$plat.tar.gz" -C "$dir" spec-tools
  rm -rf "$dir"
}

sum_for() {
  local file="$1"
  ( cd "$(dirname "$file")" && sha256_of "$(basename "$file")" ) > "$file.sha256"
}

# 0.2.0 — the good one.
make_archive 0.2.0
sum_for "$site/0.2.0/spec-tools-0.2.0-$plat.tar.gz"

# 0.3.0 — bytes fine, checksum wrong. The download must refuse it.
make_archive 0.3.0
echo "0000000000000000000000000000000000000000000000000000000000000000" \
  > "$site/0.3.0/spec-tools-0.3.0-$plat.tar.gz.sha256"

# 0.1.0 — published for a platform that is not this one, and no archive exists.
mkdir -p "$site/0.1.0"

cat > "$site/versions.json" <<EOF
{
  "tool": "spec-tools",
  "latest": "0.3.0",
  "versions": [
    {"version": "0.1.0", "platforms": ["plan9-vax"]},
    {"version": "0.2.0", "platforms": ["$plat"]},
    {"version": "0.3.0", "platforms": ["$plat"]}
  ]
}
EOF

echo "$root"

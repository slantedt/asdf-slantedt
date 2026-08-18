#!/usr/bin/env bash
# Every case runs against a real HTTP server and a real plugin directory.
#
# The plugin is COPIED to test/tmp/plugins/spec-tools before it is invoked,
# because the name it serves is derived from that directory's name. Running
# bin/list-all straight out of the repository would test a plugin called
# "asdf-slantedt", which is the one name it will never be installed under.
set -euo pipefail

repo="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bash "$repo/test/make-fixtures.sh" > /dev/null

root="$repo/test/tmp"
plugin="$root/plugins/spec-tools"
mkdir -p "$plugin"
cp -R "$repo/bin" "$repo/lib" "$plugin/"

# Port 0 lets the kernel choose, so two runs never collide.
# -u: python fully-buffers stdout when it is not a tty, so without this the
# "Serving HTTP on ... port ..." line never reaches server.log in time for the
# poll loop below to find it.
python3 -u -m http.server 0 --directory "$root/site" > "$root/server.log" 2>&1 &
server=$!
trap 'kill $server 2>/dev/null || true' EXIT

port=""
for _ in $(seq 1 50); do
  port="$(sed -n 's/.*port \([0-9]*\).*/\1/p' "$root/server.log" | head -1)"
  [ -n "$port" ] && break
  sleep 0.1
done
[ -n "$port" ] || { echo "fixture server never reported a port"; cat "$root/server.log"; exit 1; }

export SLANTEDT_TOOLS_BASE_URL="http://127.0.0.1:$port"

pass=0 fail=0
check() {
  local name="$1" expected="$2" actual="$3"
  if [ "$expected" = "$actual" ]; then
    echo "  ✓ $name"; pass=$((pass + 1))
  else
    echo "  ✗ $name"; echo "      expected: $expected"; echo "      actual:   $actual"; fail=$((fail + 1))
  fi
}
contains() {
  local name="$1" needle="$2" haystack="$3"
  case "$haystack" in
    *"$needle"*) echo "  ✓ $name"; pass=$((pass + 1)) ;;
    *) echo "  ✗ $name"; echo "      wanted substring: $needle"; echo "      in: $haystack"; fail=$((fail + 1)) ;;
  esac
}

source "$repo/lib/utils.bash"
plat="$(platform)"

echo "utils"
check "the tool name is the plugin directory, not the repository" \
  "spec-tools" "$(cd "$plugin" && bash -c 'source lib/utils.bash; tool_name')"
contains "the platform is os-arch" "-" "$plat"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]

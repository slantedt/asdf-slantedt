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

# A second copy under an unrelated name. This is what makes the tool_name
# case below prove derivation instead of coincidence: a hardcoded
# `echo "spec-tools"` would pass the spec-tools case too, but only a real
# `basename "$PLUGIN_DIR"` can pass both this one and that one.
other="$root/plugins/totally-different-tool"
mkdir -p "$other"
cp -R "$repo/bin" "$repo/lib" "$other/"

# The harness picks its own port (asking the kernel for a free one the same
# way port-0 binding would, then releasing it before the real server binds
# it) and proves readiness by asking the server for a real fixture, rather
# than parsing http.server's startup banner. Parsing "Serving HTTP ... port
# N" tied readiness to a CPython implementation detail: a bind that fails,
# blocks, or is just slow to flush all looked identical — an empty
# server.log and a silent five-second timeout, with no way to tell "dead"
# from "still starting" apart. Asking for a fixture over HTTP means
# readiness means what the suite actually needs: the server answered.
pick_port() {
  python3 -c 'import socket
s = socket.socket()
s.bind(("127.0.0.1", 0))
print(s.getsockname()[1])
s.close()'
}

pass=0 fail=0
totals_printed=0

# Single cleanup/report point for every exit path, normal or not. The normal
# path prints its own totals at the bottom of this file and sets
# totals_printed=1 first, so this is a no-op there beyond killing the server.
# If a case instead aborts the whole script early (see the warning above the
# case section below), this still fires — set -e guarantees an EXIT trap
# runs even on an `exit` from deep inside a sourced function — so the run
# ends with a visible failure and a totals line instead of stopping mid-list
# with no trace that anything was still unchecked.
finish() {
  local status=$?
  kill "${server:-}" 2>/dev/null || true
  if [ "$totals_printed" -eq 0 ]; then
    echo
    echo "$pass passed, $fail failed"
    echo "(run aborted before every case finished, exit $status — a case likely called a fail()-triggering function directly instead of through a subprocess; see the note above the case section)"
  fi
}
trap finish EXIT

port=""
tried=0
max_candidates=5
for _ in $(seq 1 "$max_candidates"); do
  tried=$((tried + 1))
  candidate="$(pick_port)"
  # -u: python fully-buffers stdout when it is not a tty, so without this a
  # crash before the buffer flushes would leave server.log looking exactly
  # like a hang.
  python3 -u -m http.server "$candidate" --bind 127.0.0.1 --directory "$root/site" > "$root/server.log" 2>&1 &
  server=$!

  ready=""
  for _ in $(seq 1 50); do
    # The process died already — most likely another process grabbed the
    # candidate port between pick_port() releasing it and this bind. Don't
    # wait out the rest of the timeout on a server that is not coming back;
    # try the next candidate now.
    kill -0 "$server" 2>/dev/null || break
    if curl -fsS "http://127.0.0.1:$candidate/spec-tools/versions.json" > /dev/null 2>&1; then
      ready=1
      break
    fi
    sleep 0.1
  done

  if [ -n "$ready" ]; then
    port="$candidate"
    break
  fi
  kill "$server" 2>/dev/null || true
  wait "$server" 2>/dev/null || true
done

[ -n "$port" ] || {
  echo "fixture server never became ready after $tried candidate port(s)"
  cat "$root/server.log"
  exit 1
}

export SLANTEDT_TOOLS_BASE_URL="http://127.0.0.1:$port"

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

# lib/utils.bash is sourced into THIS process (the line above), so that
# `platform` calls above and any direct `fail`/library calls in this file run
# here, not in a subshell. fail() ends in `exit 1`. A case that wants to
# exercise an error path (a bad checksum, an unsupported platform, a missing
# archive — Tasks 3 and 4 add these) must invoke it through a subprocess —
# `"$plugin/bin/..."` or `bash -c '...'` — never by calling a sourced
# lib/utils.bash function directly. A direct call that hits fail() would
# exit this harness process itself, silently skipping every case still to
# come. (The EXIT trap above keeps that from masquerading as a clean pass —
# it still prints whatever totals were tallied — but the right fix is to not
# let one case take the whole suite down in the first place.)

echo "utils"
# Invoked from an unrelated cwd (/tmp), via an absolute path to each copy's own
# lib/utils.bash, so cwd and the plugin directory never coincide. An
# implementation that returned `basename "$PWD"` instead of deriving from the
# script's own location (BASH_SOURCE) would fail both of these; a `cd "$plugin"`
# before invoking would have let that slip through.
check "the tool name is the plugin directory, not the repository" \
  "spec-tools" "$(cd /tmp && bash -c "source '$plugin/lib/utils.bash'; tool_name")"
check "the tool name is derived per-directory, not hardcoded" \
  "totally-different-tool" "$(cd /tmp && bash -c "source '$other/lib/utils.bash'; tool_name")"
contains "the platform is os-arch" "-" "$plat"

echo
echo "list-all"
check "every published version, ascending, space separated" \
  "0.1.0 0.2.0 0.3.0" "$("$plugin/bin/list-all")"
check "latest-stable is the index's latest" \
  "0.3.0" "$("$plugin/bin/latest-stable")"

unknown="$root/plugins/nosuchtool"
mkdir -p "$unknown"; cp -R "$repo/bin" "$repo/lib" "$unknown/"
contains "an unpublished name says which name it looked for" \
  "nosuchtool" "$("$unknown/bin/list-all" 2>&1 || true)"

echo
echo "download and install"
run_install() {
  local version="$1" dl inst
  dl="$root/dl/$version"; inst="$root/installs/spec-tools/$version"
  rm -rf "$dl" "$inst"; mkdir -p "$dl" "$inst"
  ASDF_INSTALL_TYPE=version ASDF_INSTALL_VERSION="$version" \
    ASDF_DOWNLOAD_PATH="$dl" ASDF_INSTALL_PATH="$inst" \
    "$plugin/bin/download" 2>&1 || return 1
  ASDF_INSTALL_TYPE=version ASDF_INSTALL_VERSION="$version" \
    ASDF_DOWNLOAD_PATH="$dl" ASDF_INSTALL_PATH="$inst" \
    "$plugin/bin/install" 2>&1 || return 1
  "$inst/bin/spec-tools"
}

check "a good version installs and runs" "spec-tools 0.2.0" "$(run_install 0.2.0)"
contains "a bad checksum refuses, naming the mismatch" \
  "checksum mismatch" "$(run_install 0.3.0 || true)"
# The assertion that carries the meaning: bin/install never ran on this branch
# (run_install returns early when bin/download fails), so an assertion on the
# install path would be true even if bin/download had extracted the bad
# payload and only then failed for an unrelated reason. Checking the
# extraction target ($ASDF_DOWNLOAD_PATH/spec-tools) proves the payload itself
# was never unpacked, which is what "the checksum fails closed" actually means.
[ ! -f "$root/dl/0.3.0/spec-tools" ] &&
  { echo "  ✓ a bad checksum leaves nothing extracted at the download path"; pass=$((pass + 1)); } ||
  { echo "  ✗ a bad checksum leaves nothing extracted at the download path"; fail=$((fail + 1)); }
[ ! -f "$root/installs/spec-tools/0.3.0/bin/spec-tools" ] &&
  { echo "  ✓ nothing is installed when the checksum fails"; pass=$((pass + 1)); } ||
  { echo "  ✗ nothing is installed when the checksum fails"; fail=$((fail + 1)); }
contains "a version without this platform says what it has" \
  "plan9-vax" "$(run_install 0.1.0 || true)"

echo
echo "$pass passed, $fail failed"
totals_printed=1
[ "$fail" -eq 0 ]

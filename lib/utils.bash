# Shared by every bin/ script. Sourced, never executed.
#
# The one idea worth knowing: this plugin names no tool. asdf clones a plugin
# repository to <data>/plugins/<name>, where <name> is what the user typed in
# `asdf plugin add <name> <url>` — so the directory this file lives in IS the
# tool it serves, and one repository can serve every tool published to the
# channel. Confirmed against asdf 0.18.0, which exports no ASDF_PLUGIN_NAME.

BASE_URL="${SLANTEDT_DIST_BASE_URL:-https://downloads.slantedt.com}"

PLUGIN_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

fail() {
  printf 'spec-tools channel: %s\n' "$*" >&2
  exit 1
}

tool_name() {
  basename "$PLUGIN_DIR"
}

platform() {
  local os arch
  case "$(uname -s)" in
    Darwin) os=macos ;;
    Linux) os=linux ;;
    *) fail "unsupported operating system $(uname -s); the channel publishes macos and linux builds" ;;
  esac
  case "$(uname -m)" in
    arm64 | aarch64) arch=arm64 ;;
    x86_64 | amd64) arch=x86_64 ;;
    *) fail "unsupported architecture $(uname -m); the channel publishes arm64 and x86_64 builds" ;;
  esac
  printf '%s-%s' "$os" "$arch"
}

# -f so an HTTP error is an exit code rather than an error page written into the
# file we are about to install, -L so a redirect is followed, -S so the reason is
# printed even though -s silenced the progress meter.
fetch() { curl -fsSL "$1"; }
fetch_to() { curl -fsSL "$1" -o "$2"; }

sha256_of() {
  if command -v sha256sum > /dev/null 2>&1; then
    sha256sum "$1" | cut -d' ' -f1
  elif command -v shasum > /dev/null 2>&1; then
    shasum -a 256 "$1" | cut -d' ' -f1
  else
    fail "no sha256sum or shasum on PATH; the download cannot be verified, so it will not be installed"
  fi
}

verify_checksum() {
  local file="$1" sumfile="$2" expected actual
  expected="$(cut -d' ' -f1 < "$sumfile")"
  actual="$(sha256_of "$file")"
  [ "$expected" = "$actual" ] ||
    fail "checksum mismatch for $(basename "$file"): expected $expected, got $actual. The download was truncated or the object changed under it; nothing was installed."
}

index_json() {
  local tool url
  tool="$(tool_name)"
  url="$BASE_URL/$tool/versions.json"
  fetch "$url" 2> /dev/null ||
    fail "nothing is published as '$tool' — no index at $url. That name comes from \`asdf plugin add <name> <url>\`; check it against what the channel serves."
}

# The index is written by scripts/publish-r2.bb with one version object per
# line, which is what makes these three greppable without jq. That formatting is
# a contract, and the publisher's test pins it.
versions()       { index_json | sed -n 's/.*"version": "\([^"]*\)".*/\1/p'; }
latest_version() { index_json | sed -n 's/.*"latest": "\([^"]*\)".*/\1/p'; }
platforms_for()  {
  index_json | grep "\"version\": \"$1\"" |
    sed -n 's/.*"platforms": \[\(.*\)\]}.*/\1/p' | tr -d '" ' | tr ',' '\n'
}

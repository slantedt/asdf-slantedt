# asdf-slantedt

One asdf plugin for every tool published to `https://tools.slantedt.com`.

```
asdf plugin add spec-tools https://github.com/slantedt/asdf-slantedt
asdf install spec-tools latest
```

The plugin names no tool. It serves whatever name you add it under, because
asdf clones it to `<data>/plugins/<name>` and the scripts read that directory's
name. A second tool needs a prefix in the bucket, not a second plugin.

## What the channel looks like

```
tools.slantedt.com/<tool>/versions.json
tools.slantedt.com/<tool>/<version>/<tool>-<version>-<platform>.tar.gz
tools.slantedt.com/<tool>/<version>/<tool>-<version>-<platform>.tar.gz.sha256
```

`<platform>` is one of `macos-arm64`, `macos-x86_64`, `linux-x86_64`. Each
archive holds one executable at its root, named for the tool. The checksum is
verified before anything is installed, and a mismatch installs nothing.

`versions.json` is the listing, because R2 serves no directory index:

```json
{
  "tool": "spec-tools",
  "latest": "0.2.0",
  "versions": [
    {"version": "0.2.0", "platforms": ["macos-arm64", "macos-x86_64", "linux-x86_64"]}
  ]
}
```

One version object per line, which is what lets the plugin read it with `sed`.
A fresh Mac has no `jq`, and an install path that needs a package manager first
is not an install path.

## Publishing a new tool

Upload the layout above under a new prefix. Nothing here changes.

## Tests

`bash test/run.sh` builds a fixture site, serves it on a random port, and runs
the plugin against it — including a deliberately corrupted checksum and a
version published for a platform this machine is not. `just test` is the same
thing.

## The distribution surface

The R2 bucket and custom domain this plugin reads from are owned by
[`slantedt/slantedt-dist`](https://github.com/slantedt/slantedt-dist), not by
this repository — the same surface also serves Homebrew and direct downloads.
`just channel-up` lives there.

# asdf-slantedt

One asdf plugin for every tool published to `https://downloads.slantedt.com`.

```
asdf plugin add spec-tools https://github.com/slantedt/asdf-slantedt
asdf install spec-tools latest
```

The plugin names no tool. It serves whatever name you add it under, because
asdf clones it to `<data>/plugins/<name>` and the scripts read that directory's
name. A second tool needs a prefix in the bucket, not a second plugin.

The checksum published alongside each archive is verified before anything is
installed, and a mismatch installs nothing.

## The distribution surface

This repository is a client, not the owner. The R2 bucket, the custom domain,
the object layout and the publisher all belong to
[`slantedt/slantedt-dist`](https://github.com/slantedt/slantedt-dist) — see
that repository for the layout this plugin reads. The same surface also
serves Homebrew formulae and people downloading a file directly; this plugin
is one of three clients.

## Tests

`bash test/run.sh` builds a fixture site, serves it on a random port, and runs
the plugin against it — including a deliberately corrupted checksum and a
version published for a platform this machine is not. `just test` is the same
thing. The suite points the plugin at the fixture server by setting
`SLANTEDT_DIST_BASE_URL`, the same override variable you can set to point at
any other host.

# asdf-slantedt

The distribution channel for slantedt tools, and (in a later task) the asdf
plugin that installs them.

Binaries are published to Cloudflare R2 (`slantedt-tools-dist`) and served
over `https://tools.slantedt.com`, one prefix per tool. The plugin that reads
this channel and the recipes that build it live in this one repository,
because they are two halves of one contract.

## Recipes

- `just channel-up` — create the R2 bucket, attach the `tools.slantedt.com`
  custom domain, and prove the channel serves by round-tripping a probe
  object. Idempotent: safe to re-run.
- `just channel-status` — report whether the bucket exists and the domain is
  attached, without changing anything.

Auth comes from the `wrangler` OAuth session on this machine. Attaching the
custom domain writes a DNS record; if the OAuth session isn't scoped for
that, set `CLOUDFLARE_API_TOKEN` (a token with `Zone:Read` on `slantedt.com`
is enough) for one run — it's cached in the gitignored `.cf-zone-id` and
never needed again after that.

```bash
CLOUDFLARE_API_TOKEN=… bb channel-status   # caches .cf-zone-id
just channel-up
```

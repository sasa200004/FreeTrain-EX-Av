# FreeTrain EX Av standard core bundle

This directory is an independent clean-build test using the historical standard
plugin bundle described by `plugins/core.ftprofile.xml`.

## Included runtime plugins

- `system`
- `jp.co.tripod.chiname.financial.bank`
- every `org.kohsuke.freetrain.*` plugin

This resolves to 88 plugin directories in the preserved distribution. All other
third-party plugin directories from the larger archive are intentionally omitted.

`core.ftprofile.xml` documents this distribution set, but the recovered
`Core.parseProfile` implementation does not actually parse that XML. Reproducible
selection is therefore enforced by placing exactly those directories under the
runtime `plugins` directory.

Run `build.ps1` to create `artifacts/FreeTrain/FreeTrain.exe`.

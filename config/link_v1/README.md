# Link v1 contract (vendored)

The JSON Schemas in `schemas/` are copied unchanged from the Lipford-Dutch
`link-protocol` repository at commit `416d2b4` (Draft 1, 2026-12-19). Cairn
validates what it receives and sends against them at runtime
(`Link::Schema`), and the test suite checks every fixture and signing vector,
copied to `test/fixtures/files/link_v1/` from the same commit.

To update: copy `schemas/` and `fixtures/` from a newer commit of that
repository, change the commit above, and run `bin/rails test test/models/link`.

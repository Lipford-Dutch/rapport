# Link v1 schemas

Copied unchanged from the Lipford-Dutch `link-protocol` repository
(`schemas/`) at the commit in `PINNED`. Rapport validates every Link v1
document it receives or sends against them. The matching fixtures and
Standard Webhooks vectors are in `test/fixtures/files/link_v1/`.

To update: copy `schemas/` and `fixtures/` again from a newer commit,
write that commit to `PINNED`, and run `bin/rails test test/lib/link`
(with `LINK_PROTOCOL_DIR` set to the checkout to also check for drift).

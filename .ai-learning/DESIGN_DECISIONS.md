# Design decisions (as found and kept)

- **Bridge token in a 0600 file, not Keychain:** external local agents must read it. `BridgeCredential` creates the file exclusively, refuses links and non-owned files, and replaces it atomically. Agent and provider credentials stay in Keychain. See [LINKS_GROUPING_AND_CREDENTIALS](../docs/LINKS_GROUPING_AND_CREDENTIALS.md).
- **Custom feeds use libcurl, built-in feeds use URLSession:**
  - Custom feeds need the address check at the socket and no redirects.
  - Built-in feeds follow up to five redirects, guarded by `RedirectPolicy`.
  - Since 2026-12-15, `RedirectPolicy` uses the same address policy as the C transport (`ws_feed_public_address`). IPv4-mapped and `64:ff9b::/96` NAT64 addresses are judged by their embedded IPv4 address.
- **Exports never replace an existing file:** they use `O_EXCL|O_NOFOLLOW`. Since 2026-12-15 a failed write also removes the inode the call created, after checking that device and inode still match.
- **Group repairs are append-only receipts with idempotent operation IDs.** A split moves every `members` row whose canonical form matches a selected source.

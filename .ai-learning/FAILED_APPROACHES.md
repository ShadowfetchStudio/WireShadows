# Failed approaches

- **2026-12-15:** Running pytest with a `TMPDIR` that did not exist made the session-scoped Swift compile fail, which looked like 26 failures and 200 errors. Create `TMPDIR` first.
- **2026-12-15:** The first version of the imported-journal split test left the `canonical-v2` migration row in place. The Python runtime then failed with "source membership changed" for a different reason. Delete that row when seeding pre-v2 data.

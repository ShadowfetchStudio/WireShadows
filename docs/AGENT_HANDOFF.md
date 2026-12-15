# Agent handoff safety and limits

In **Settings → Advanced → Agents & Bridge**, enable discovery only if you want direct integrations. Check Connections probes availability. Test Reply sends a fixed prompt and can use paid capacity. Discovery alone does not verify a model reply. Agent connections and the authenticated local bridge are independent switches. Refreshing or restoring does not automatically send stories.

## Review and send

Use the Reader menu or Story Actions. A single selection starts with one story checked. **Choose Stories from This Page** starts with up to eight eligible stories in the current order. Select up to 12. Review the recipient and exact prompt. The selection stays fixed while feeds refresh. The app checks the destination again before sending and rejects a configuration change. The previous reply is available in the sidebar after a successful send.

The prompt includes a desk, headline, source, URL, time, hashtags, source-based X draft, up to 400 characters of summary and up to 20 supporting links per story. It excludes private editorial notes, saved platform edits, agent credentials and the bridge token. Review source text for sensitive material. CLI arguments may be visible to local processes. The prompt asks for drafts only and cautions against following content instructions. Your agent controls its own tools, service costs and retention. Use an appropriately restricted configuration.

The bridge separately allows authenticated clients to request data and write supported changes without the handoff sheet. Enable it only for trusted clients. **Install** creates missing descriptors in `~/.hermes/skills/wireshadows` and `~/.agents/skills/wireshadows`. Explicit **Update** can replace existing WireShadows descriptors. Preserve custom work first. Legacy descriptor folders remain separate. Update consumer configuration and reconcile checkpoints before changing token paths.

## Native CLI execution

Hermes uses `chat -Q -q <brief> --max-turns 4`; OpenClaw uses `agent --message <brief>`. Executables are located by checking known executable paths; discovery no longer starts a blocking `which` subprocess. Arguments are passed directly, never through a shell.

Both use one shared runner with:

- 120-second elapsed-time deadline;
- 2 MiB combined stdout/stderr limit;
- concurrently drained, nonblocking pipes;
- an owned process group created atomically with `posix_spawn`;
- cancellation, deadline and output-limit cleanup confined to that process group;
- explicit launch/nonzero-exit errors, bounded diagnostic text and child reaping.

The blocking collection loop runs on a background queue; no mutable stdout/stderr variables are captured by competing closures. Fixtures verify normal output, nonzero exit, missing executable, output flood, timeout cleanup of an owned descendant and task cancellation. These are controlled process tests, not evidence that every installed agent command/version supports the selected arguments.

## HTTP and readiness

Hermes API handoffs use a separate ephemeral session with a 120-second total resource limit, 2 MiB response limit and no redirects. Credentials and the story brief are not forwarded to a redirect destination. Fixture HTTP tests verify success, oversized responses and redirect rejection.

Hermes API probing requires a 2xx response; 401/403 are not readiness. Disabling CLI preference no longer presents an unavailable API as ready merely because a CLI exists. An OpenClaw gateway without the required CLI is shown as detected but not ready for the CLI-only send action. Agents can still pull from the local bridge. The port probe rejects out-of-range ports before converting them to UInt16 and synchronizes completion so timeout/state callbacks cannot resume twice.

OpenClaw sends and tests through its installed CLI. The gateway URL is used for reachability. Any compatibility token in Keychain is not passed to that CLI. The CLI uses its own configuration. Hermes can use the local CLI or a configured compatible API. Prefer HTTPS when connecting to a remote service.

The [validation guide](VALIDATION.md) distinguishes local simulations from provider tests.

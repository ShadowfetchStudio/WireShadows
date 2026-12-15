# Optional World Monitor digest

The direct news desks work on their own. World Monitor is disabled at setup and after import. Enable it only for an endpoint you control or are authorized to use. Review the [source and retention notes](DATA_RIGHTS.md) before connecting.

## Connect

1. Open **Settings → Advanced → World Monitor**. Enter the final server origin. Use HTTPS for remote servers. HTTP is accepted only for loopback. Do not include a path, query, fragment or inline credentials.
2. Choose `full`, `tech`, `finance`, `happy`, `commodity` or `energy`. If needed, enter the optional key. Save credential changes under **Advanced → Credentials**.
3. Choose **Test World Monitor connection** to check access and digest format. This sends a request and can consume provider quota. It saves no story, snapshot or consumer event. A successful connection does not establish accuracy or content rights.
4. Enable the connector and refresh. Disabled desks remain excluded. Check Operations for stale, partial or unavailable coverage.

## What the client does

It requests `GET /api/news/v1/list-feed-digest?variant=tech&lang=en` with your chosen variant. An optional key travels in the `X-WorldMonitor-Key` header. The temporary session refuses redirects, limits the total resource time to 20 seconds and caps the body at 4 MiB. It reports configuration, transport, authentication, authorization, rate, format and size errors without printing the key or raw error response.

The parser expects a `categories` object containing `items` arrays. It uses provider publication times in epoch milliseconds and original HTTP or HTTPS links. Missing or invalid fields, items beyond the lookback and dates more than five minutes ahead are skipped. Technology maps to Tech and Finance to Business. Unknown categories fall back to World. Publisher names, provider observations and available assessments remain attributed in the journal.

The integration uses only the news digest. The historical [service definition](https://github.com/koala73/worldmonitor/blob/a12f5bb0a9c551410417692d8e8afa30979ae05b/proto/worldmonitor/news/v1/service.proto) and [message definition](https://github.com/koala73/worldmonitor/blob/a12f5bb0a9c551410417692d8e8afa30979ae05b/proto/worldmonitor/news/v1/list_feed_digest.proto) correspond to the original compatibility work. Compatibility with a particular server depends on its actual response.

The local [story model](STORY_MODEL.md), [group repairs](GROUP_REPAIRS.md), [backups](RESEARCH_RECOVERY.md) and [consumer delivery](CONSUMER_RECOVERY.md) apply to this data. Removing a key or turning off the connector stops future retrievals. It does not erase retained research or exported copies.

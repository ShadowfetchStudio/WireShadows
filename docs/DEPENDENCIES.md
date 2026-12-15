# Dependencies and notices

## Mac application

The reader uses SwiftUI and AppKit with Apple’s Foundation, Combine, Security, CryptoKit, Network, UserNotifications and JavaScriptCore frameworks, system SQLite and system libcurl. The feed and public redirect adapter in `Sources/Native` calls libcurl from Swift. The executable targets `arm64-apple-macos14.0`. There is no embedded browser, Python service, Node runtime, external package manager or cloud SDK in the application.

The [text parser build](../tools/twitter-text/README.md) produces the pinned JavaScript used for weighted X draft lengths. The checked-in parser runs locally under JavaScriptCore. The release includes these notices.

| Dependency | License |
| --- | --- |
| twitter-text 3.1.0 | [Apache 2.0](../Resources/vendor/twitter-text-LICENSE.txt) |
| twemoji-parser 11.0.2 | [MIT](../Resources/vendor/twemoji-parser-LICENSE.txt) |
| punycode 1.4.1 | [MIT](../Resources/vendor/punycode-LICENSE.txt) |

The parser does not include Twemoji image assets. `build.sh` verifies `Resources/vendor/SHA256SUMS` before signing. For an intentional parser update, inspect the lockfile, regenerate and review the bundle and notices, then run the Unicode and weighted-length fixtures. No parser regeneration is required for an ordinary build.

## Optional maintenance

The five standalone helpers in `tools/recovery` ship as source. They need Python 3.10+ with standard-library SQLite and JSON support. Isolated interpreter mode avoids loading Python packages from the user’s environment. No PyPI dependencies are needed for these commands.

## Test harness

The retired service’s Python implementation is retained under `tests/reference` to test existing journal and API behavior. The app never loads it. Its [pinned dependency list](../tests/reference/requirements.lock) and [provenance](../tests/reference/dependency-provenance.json) apply only to tests. Rebuild that lock deliberately using `tools/lock_python_dependencies.py` and review the changes before installing anything.

In a disposable development environment, audits can be run with

```sh
pip-audit -r tests/reference/requirements.lock --require-hashes --strict --progress-spinner off
(cd tools/twitter-text && npm audit --audit-level=low)
```

A successful audit reflects the databases and dependencies checked at that time. Earlier results in `docs/audits` are historical. See [validation](VALIDATION.md) for the checks performed on this build.

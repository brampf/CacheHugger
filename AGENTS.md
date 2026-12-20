# Working on CacheHugger

Start with [README.md](README.md) for commands and [DESIGN.md](DESIGN.md) for decisions.

## Rules

- No third-party dependencies and no network requests.
- Never test deletion on a real cache. Use `CacheFixture`, or start the app with `HF_HUB_CACHE` set to a synthetic folder.
- A change to scanning or deletion needs a test. Keep the deletion rules in DESIGN.md true.
- Compare new scanner behavior with a real cache, read-only. Fixtures only contain what we already know.
- Leave anything in the cache that is not understood.
- Generated files belong in `build/`, which is ignored.

## Before delivery

Run `scripts/test.sh` and `scripts/build.sh`. Add user-visible changes to CHANGELOG.md.

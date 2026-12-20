# Working on CacheHugger

Start with [README.md](README.md) for commands and [DESIGN.md](DESIGN.md) for decisions.

## Rules

- No third-party dependencies and no network requests.
- Never test deletion on a real cache. Use `CacheFixture`, or start the app with `HF_HUB_CACHE` set to a synthetic folder.
- A change to scanning or deletion needs a test. Keep the deletion rules in DESIGN.md true.
- Compare new scanner behavior with a real cache, read-only. Fixtures only contain what we already know.
- Leave anything in the cache that is not understood.
- Generated files belong in `build/`, which is ignored. The exception is `docs/`, which holds the README images: `scripts/make-icon.py` exports `icon.png`, and the screenshots are taken from a release build.

## Before delivery

Run `scripts/test.sh` and `scripts/build.sh`. Add user-visible changes to CHANGELOG.md under "Unreleased".

## Releasing

1. Move the "Unreleased" entries in CHANGELOG.md under a new version heading with the date.
2. Set `MARKETING_VERSION` to that version and raise `CURRENT_PROJECT_VERSION` by one, in both build configurations of the project.
3. Commit, then tag the commit `v<version>`.

![CacheHugger app icon](docs/icon.png)

# CacheHugger

A native macOS app that shows what is in your Hugging Face cache, how much space it takes and which apps use it, and that removes what you no longer need without breaking the rest. Widgets keep the size of the cache in view on your desktop.

![The library: every cached model with its size, type, format and the apps that use it, and details of the selected model](docs/library.png)

- **Overview:** every cached repository as a tile sized by disk use.
- **Type:** language, vision, image or video generation, embedding, audio or draft model, and whether it is a mixture of experts, without looking it up on Hugging Face. The sidebar lists each type.
- **Details:** format, architecture, quantizations, context length, license, revisions and related models, read from the cached files themselves.
- **Used by:** processes that have a model open right now, the LM Studio and Bionic library, models installed in Splash, and engines that pin a revision. Everything else is listed under Other.
- **Delete precisely:** a repository, one quantization or pipeline component, or one revision. Before you confirm, you see how much space it really frees.
- **[Widgets](#widgets):** the size of the cache and its largest repositories on the desktop or in Notification Center. A click opens them in the app.
- **Clean up:** abandoned downloads, files without a model, empty repositories, the Xet transfer cache and older revisions.

![The overview: a treemap of the cache by disk use, colored by format](docs/overview.png)

CacheHugger makes no network requests. It has no third-party dependencies and does not need Python or the `hf` command-line tool.

## Requirements

A Mac with Apple silicon and macOS 27. Building needs Xcode 27 with Swift 6.2 or later.

## Install

There are no prebuilt downloads yet. Clone the repository, then build the app and copy it to Applications:

```bash
git clone https://github.com/brampf/CacheHugger.git
cd CacheHugger
scripts/build.sh
cp -R build/DerivedData/Build/Products/Release/CacheHugger.app /Applications/
```

## Build and test

```bash
scripts/build.sh            # Release build; prints the path of the app
scripts/test.sh             # All tests; they use synthetic caches only
```

Or open `CacheHugger.xcodeproj` and run the `CacheHugger` scheme. Builds are signed ad hoc, so no Apple developer account is needed. A copy downloaded from elsewhere is not notarized, and macOS will ask for confirmation before it opens.

`build.sh` records the Git commit, which the About window shows after the version. Uncommitted changes add `-dirty`. Builds made in Xcode show the build number instead.

## Cache location

CacheHugger looks in `~/.cache/huggingface/hub`. If your cache is elsewhere, choose the folder in Settings. Apps started from the Dock do not see variables from your shell profile; `HF_HUB_CACHE`, `HF_HOME` and `XDG_CACHE_HOME` apply only if you start the app from a shell that sets them.

## Widgets

A small version of the overview, in three sizes:

![The widgets in three sizes: size of the cache, space available and, in the larger two, a treemap of the largest repositories](docs/widgets.png)

| Size | Shows | A click opens |
|---|---|---|
| Small | Size of the cache, number of repositories, share of each format, space available | The overview |
| Medium | Size of the cache, space available and a treemap of the largest repositories | The repository you click, otherwise the overview |
| Large | The same with more repositories, a legend and the time of the last update | The repository you click, otherwise the overview |

To add one, open CacheHugger once, then right-click the desktop, choose Edit Widgets and search for CacheHugger.

The widgets only read and never delete. They read the cache themselves, so they stay current when the app is not running. macOS decides when they update, typically every half hour, and sooner while the app is open.

Widgets use the standard folder or the one chosen in Settings, but not `HF_HUB_CACHE` and the other variables. They do not show which apps use a model or what can be cleaned up.

## Limits

- "Used by" covers processes of your own user account. A model in the LM Studio library is known to the app, but may never have been loaded.
- "Other" means that none of the apps CacheHugger knows explains a repository. Another app may still need it.
- The type comes from the cached files. A GGUF model whose vision projector was not downloaded counts as a language model.
- The LM Studio index and the Splash records are private files. If their format changes, that section and its warnings disappear and everything else keeps working. Splash is read from its standard folder only, not from `SPLASH_DATA_DIR`.
- "Similar name" relations are a guess from repository names. "Base model" relations come from the model card or GGUF header.
- Deleted files do not go to the Trash.

## Documentation

- [DESIGN.md](DESIGN.md): decisions and safety rules
- [CHANGELOG.md](CHANGELOG.md): changes in each version

## Contributing

Issues and pull requests are welcome. [AGENTS.md](AGENTS.md) lists the project's rules, for people and coding agents alike. Most important: never test deletion on a real cache, and every change to scanning or deletion comes with a test.

CacheHugger is not affiliated with Hugging Face, LM Studio, Splash or the makers of any model.

## License

[MIT](LICENSE)

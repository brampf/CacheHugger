# Design

## Native implementation instead of the `hf` CLI

Hugging Face publishes the [cache layout](https://huggingface.co/docs/hub/local-cache) as a language-neutral specification, including rules for tools that delete. CacheHugger implements that specification directly.

| | `hf` CLI | Native |
|---|---|---|
| Dependencies | Python, `huggingface_hub` and its packages, or a bundled runtime | None |
| Repositories, revisions, sizes | Yes | Yes |
| Processes using a model, LM Studio and Splash libraries | No | Yes |
| Format, architecture, quantization, model type | No | Yes |
| Deleting one quantization | File by file | Yes |
| Risk | Version on the user's Mac varies | We must follow changes to the layout |

The last row is the cost of this decision. Tests on synthetic caches cover each documented layout, and anything unknown is left alone.

`hf cache prune` removes every revision without a branch or tag. Downloads of a fixed commit never have one, so that would delete models in use. CacheHugger suggests such a revision only if a newer one of the same repository is cached, and never preselects it.

## Structure

- `Packages/CacheKit`: scanning, metadata, process detection and deletion. Foundation only, no UI.
- `Packages/CacheKit/Sources/TreemapLayout`: geometry of the overview.
- `CacheHuggerWidgets`: the widget extension. `Shared` holds the colors and formats it has in common with the app.
- `CacheHugger`: the SwiftUI app. `AppModel` owns all mutable state; scanning and deletion run off the main actor.

## Deletion rules

1. Planning (`CacheSnapshot.plan`) is a pure function. The confirmation and the deletion use the same one.
2. `CacheCleaner` scans again before it deletes, because another process may have started to use a file.
3. It takes the `flock` locks of the affected downloads and refuses if one is held, or if any process has affected content open or mapped.
4. Snapshots go before blobs. An interruption leaves unused files, never a model with missing ones.
5. Shared content (`hub/blobs`) is removed under its lock, only if its manifest is readable and no link to it remains. Links missing from the manifest count too.
6. Links are never followed, and paths outside the cache are refused.
7. "Unreferenced" requires that neither path nor inode is used by a revision. `URL.standardizedFileURL` may resolve links, so paths are normalized lexically.

## Detecting use

Open files and memory mappings of the user's processes are compared with cached files by device and inode (`libproc`). Mappings matter because inference engines often close a model file after mapping it. For Python and Node, the script name is shown; other arguments may hold secrets and are discarded.

LM Studio and Splash also record which cached models they know. LM Studio names folders, so a warning about it covers the whole repository. Splash names every file it links, so a warning names exactly the installations that lose one, including those that only use the repository as a draft model. Both records are read, never written.

Other lists repositories that none of these explain. It is a list to review, not a cleanup suggestion: an app CacheHugger does not know may still need them.

## Model type

The type says what a model does. Mixture of experts is shown separately because it describes how a model is built, and models of any type can use it. The cached files decide first, because they show what this download can do; the model card's `pipeline_tag` only fills gaps:

1. Draft: `config.json` names a draft architecture or carries a DFlash or EAGLE section, or every GGUF is a draft head.
2. Image or video generation: a diffusers `model_index.json` or `modular_model_index.json`.
3. Vision: `vision_config` in `config.json`, or a GGUF model with its vision projector (`mmproj`).
4. The model card's `pipeline_tag`.
5. Embedding: a GGUF with a pooling type. Language: a causal language model in `config.json`, or a GGUF model of any other architecture.

Without any of these the type stays empty. A GGUF repository whose projector was not downloaded counts as a language model, because that is what the cached files can do.

This needs access to other processes and to a folder outside any container, so the app is not sandboxed and cannot be distributed through the Mac App Store.

## Widgets

The widgets scan the cache themselves instead of showing data left by the app, so they stay correct when the app is not running. An app group would be the usual way to share data, but it needs a developer team, and builds are signed ad hoc.

Widget extensions must be sandboxed. Two read-only exceptions make the scan possible: the file system, because the cache folder can be chosen freely and entitlements are fixed at build time, and the app's preferences, which hold that choice. The widgets cannot write, and never delete.

"Open Now" and "Clean Up" are left out. Both depend on the files other processes have open, which the sandbox hides, and a wrong answer would invite deleting a model in use.

Links of the form `cachehugger://repo/<folder name>` open the app. Any app can send one, so a link may only navigate.

## Interface

Standard macOS structure: sidebar, sortable table, inspector, system materials. Color identifies the format and is limited to three hues plus gray that remain distinguishable with color vision deficiencies; names and legend carry the same information.

The icon is original artwork generated by `scripts/make-icon.py` as an Icon Composer document, so the system applies the Liquid Glass material.

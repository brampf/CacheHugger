# Changelog

All notable changes to CacheHugger. Versions follow [Semantic Versioning](https://semver.org).

## Unreleased

## 0.3.1 – 2026-12-29

### Fixed

- Narrow tiles in the widgets show a rounded size instead of cutting it off

## 0.3.0 – 2026-12-29

### Added

- Widgets in three sizes that show the size of the cache, the space available and the largest repositories. A click opens the app, or the repository itself.

## 0.2.0 – 2026-12-20

### Added

- Model type for each model: language, vision, image or video generation, embedding, audio or draft model, read from the cached files
- Mixture of experts, with the number of active experts
- Sidebar section for each type and one for mixtures of experts
- "Other" in the sidebar for repositories that no known app uses
- Models installed in Splash, in the sidebar, the list and the details
- Deletion warnings that name the Splash models losing a file they need
- Version and Git commit in the About window
- MIT license

### Fixed

- The app icon lost its orange background in the Dark icon style

## 0.1.0 – 2026-12-20

First version.

- Overview of the Hugging Face cache as a treemap by disk use
- Table with search, sorting and details for models, datasets and spaces: format, architecture, quantizations, context length, license, revisions and related models
- Processes that have cached files open, the LM Studio and Bionic library, and engines that pin a revision
- Deletion of repositories, revisions and single variants, aware of files shared between repositories
- Cleanup of abandoned downloads, unused files, empty repositories, the transfer cache and older revisions

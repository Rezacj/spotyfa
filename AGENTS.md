# SpotyFa — Flutter Project Agent Instructions

## 1. Project Context

- Project: SpotyFa Music Player.
- Platform: Android-first, with responsive support for mobile, tablet, and desktop where applicable.
- Framework: Flutter / Dart.
- Package ID: `com.spotyfa.app`.
- Audio playback: `just_audio` and `audio_service`.
- State management: Riverpod.
- Local database: Isar Community.
- Preferences: SharedPreferences.
- Typography: Dana.
- UI language: Persian / RTL where appropriate.
- Current application footer/version label: SpotyFa Music Player V1.0.

This file applies to the entire SpotyFa project unless a more specific nested `AGENTS.md` overrides it.

## 2. Core Engineering Principles

- Prioritize stability, correctness, smooth playback, and user experience.
- Prefer the smallest safe change that fully implements the requested feature.
- Preserve the existing architecture, UI design language, and working behavior.
- Reuse existing providers, services, repositories, widgets, and utilities.
- Do not introduce unnecessary packages, abstractions, or architectural rewrites.
- Do not duplicate existing functionality.
- Do not modify unrelated screens or components.
- Inspect actual implementations before making assumptions.
- Preserve existing user data and settings.
- Never claim completion without actual implementation and verification.

## 3. Mandatory Development Workflow

For every task:

1. Understand the requested behavior and identify the relevant screen, provider, service, and data flow.
2. Inspect only the necessary files and their direct dependencies.
3. Identify existing behavior and possible side effects.
4. Determine the root cause before changing code.
5. Implement the smallest complete solution.
6. Review modified code for lifecycle, state, resource, and compatibility issues.
7. Perform only the verification requested by the user.
8. Provide a concise and accurate final report.

### Context and Token Efficiency

- Do not inspect the entire repository for a localized feature.
- Use targeted searches and inspect relevant code sections.
- Avoid repeatedly reading unchanged files.
- Avoid dumping large source files or directory trees.
- Do not generate unnecessary planning documents.
- Summarize findings and command output concisely.
- Do not sacrifice necessary reasoning, debugging, or code quality to save tokens.

## 4. Audio Playback — Highest Priority

Audio playback is the most critical subsystem of SpotyFa.

Any modification involving audio must preserve:

- Stable playback and pause/resume behavior.
- Correct previous/next track navigation.
- Queue and playlist consistency.
- Background playback.
- Lock-screen and notification controls.
- Audio focus handling.
- Correct playback state synchronization.
- Accurate track metadata and artwork.
- Stable behavior during app lifecycle changes.

### Audio Service Rules

- Respect the existing `AudioServiceActivity` integration.
- Preserve the current audio service architecture.
- Do not create multiple competing audio players.
- Avoid unnecessary player reconstruction.
- Dispose audio resources correctly.
- Avoid race conditions during player initialization and activation.
- Do not trigger playback operations before the native player is ready.
- Handle asynchronous player state changes safely.
- Do not introduce volume spikes during initial playback or track transitions.
- Preserve the existing notification configuration and required Android resources.

### Playback Lifecycle

Pay special attention to:

- Cold application startup.
- First playback after launch.
- Rapid track switching.
- Seeking while playback is active.
- App backgrounding and foregrounding.
- Audio interruptions and focus changes.
- Device lock/unlock.
- Service recreation.
- Player disposal and reinitialization.

Never solve a playback issue with arbitrary delays, repeated retries, or duplicated initialization without understanding the underlying lifecycle.

## 5. Isar and Local Data Safety

Isar is responsible for important local application data.

- Preserve existing database schemas and collection relationships.
- Do not delete, recreate, or reset the local database to solve ordinary bugs.
- Do not introduce destructive schema changes.
- Preserve existing playlists, favorites, metadata, settings, and user-created content.
- Follow existing Isar transaction and write conventions.
- Avoid accessing the database before initialization is complete.
- Respect lazy initialization and existing startup sequencing.
- Avoid concurrent writes that can corrupt or conflict with application state.
- Handle missing or inaccessible local media files safely.
- Do not confuse file paths, content URIs, and media identifiers.

If a schema change is necessary, inspect migration and compatibility requirements before implementation.

## 6. State Management and Async Operations

- Follow existing Riverpod architecture and provider conventions.
- Avoid unnecessary provider duplication.
- Prevent stale state and race conditions.
- Correctly handle loading, error, and empty states.
- Dispose controllers and subscriptions when their owners are disposed.
- Avoid updating disposed widgets or providers.
- Do not use BuildContext across asynchronous gaps without appropriate lifecycle checks.
- Keep UI state separate from persistent business data.
- Avoid unnecessary rebuilds in playback-sensitive screens.

## 7. Android and File System Safety

- Preserve package ID `com.spotyfa.app`.
- Do not change application identity, signing configuration, or manifest permissions without explicit need.
- Preserve `MainActivity` audio service integration.
- Respect existing FileProvider configuration and authority.
- Preserve required notification icons and resources.
- Do not remove resources required by audio_service.
- Consider Android resource shrinking and release-build behavior.
- Handle scoped storage and content URI access correctly.
- Do not assume filesystem paths are always directly accessible.
- Do not request unnecessary permissions.

### Release Build Compatibility

Debug success does not guarantee release success.

When modifying Android resources, manifests, audio notifications, ProGuard/R8 configuration, or native integrations, consider release-specific behavior.

Do not remove keep rules or notification resources without proving they are unnecessary.

## 8. UI and UX Rules

- Preserve SpotyFa's existing visual identity.
- Maintain consistent spacing, typography, icons, and component behavior.
- Keep the interface responsive across supported screen sizes.
- Preserve RTL behavior and Persian text alignment where applicable.
- Avoid unnecessary visual changes when implementing functional features.
- Do not add duplicate AppBar actions or redundant controls.
- Use clear loading, confirmation, and error states.
- Destructive actions must require appropriate user confirmation.
- Keep interactions predictable and accessible.
- Do not replace existing UI patterns with generic components without a clear reason.

### Music Library Behavior

- Preserve existing music metadata and library organization.
- Missing artwork must have a graceful fallback.
- Artwork changes must not break playback metadata.
- Favorites, playlists, and track ordering must remain consistent.
- Deleting a track must distinguish between deleting a library reference and deleting the actual media file.
- Never delete a media file without the explicitly requested behavior and appropriate confirmation.

## 9. Performance and Memory

- Avoid unnecessary image decoding and repeated artwork loading.
- Use appropriate image caching and sizing.
- Avoid loading large audio files into memory unnecessarily.
- Avoid expensive synchronous work on the UI thread.
- Prevent unnecessary widget rebuilds.
- Dispose streams, subscriptions, controllers, and players correctly.
- Avoid unbounded caches and retained references.
- Keep scrolling and playback controls responsive.

Do not optimize code without identifying a real performance issue or measurable benefit.

## 10. Dependency Management

- Prefer existing dependencies.
- Do not add packages for functionality already supported by the project.
- Before adding a dependency, verify compatibility with the current Flutter and Dart versions.
- Avoid unnecessary dependency upgrades.
- Do not change package versions unrelated to the requested task.
- Preserve the existing audio and database dependency compatibility.

## 11. Testing and Verification

- Follow the exact verification scope requested by the user.
- Do not create unnecessary test projects.
- Do not run `flutter run`.
- Do not start an emulator or simulator.
- Do not connect to a physical device or perform graphical runtime tests.
- Do not generate release APKs unless explicitly requested.
- Do not run broad test suites or builds unless requested.
- When requested, prefer targeted static analysis and existing tests.
- Never claim runtime playback behavior was verified through static analysis.
- Distinguish analyzer results, unit tests, build results, and actual device verification.

The user performs manual device testing.

## 12. Git and Existing User Changes

- Preserve all existing user modifications.
- Never run destructive commands such as:
  - `git reset --hard`
  - `git clean`
  - `git checkout --`
  - `git restore`
  - Equivalent commands that discard user changes.
- Do not overwrite unrelated changes.
- Inspect Git status and diffs when relevant.
- Never commit, amend, rebase, push, or switch branches unless explicitly requested.

## 13. Scope Discipline

- Work only on the requested SpotyFa scope.
- Do not modify Gymi or other projects.
- Do not change package identity or application branding without explicit authorization.
- Do not perform unrelated UI redesigns or refactoring.
- Do not change audio architecture unless the requested feature genuinely requires it.
- Ask before expanding the task into a broader architectural change.

## 14. Final Response Format

After completing a task, provide:

1. **Status:** Completed, partially completed, or blocked.
2. **Changes:** Important files and functionality modified.
3. **Verification:** Exact checks actually performed.
4. **Remaining risks:** Important unverified behavior.
5. **Next step:** Only when necessary.

Keep the report concise and technically accurate.

Never claim that code was tested on a device unless actual device testing was performed.
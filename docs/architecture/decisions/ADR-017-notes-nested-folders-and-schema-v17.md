# ADR-017: Notes Nested Folder Data Model and Schema Version 17

- **Status:** `accepted` *(CI pending — `app_database.g.dart` `build_runner` regeneration, `flutter analyze`, and `flutter test` require Flutter SDK outside this container)*
- **Date / Version:** 2026-12-08 / Stage 3B (`AppDatabase.schemaVersion = 17`, `schema_contracts.json = 17`)
- **Affected Docs:** [`PROJECT_CONSTITUTION.md`](../../../PROJECT_CONSTITUTION.md), [`docs/architecture/data-and-persistence.md`](../data-and-persistence.md), [`docs/architecture/shared-foundation.md`](../shared-foundation.md), [`docs/architecture/module-boundaries.md`](../module-boundaries.md)

---

## Context

Daywell Notes previously represented folder membership only through a flat lowercased `notes.category` string paired with an `app_settings['notes_custom_folders']` JSON array. That flat representation cannot support nested subfolders, preserve distinct folders that happen to share the same leaf name under different parent folders, or enforce relational folder integrity and sibling ordering cleanly.

Stage 3B introduces the foundational nested-folder data model, pure-Dart tree helpers, transactional repository support, and non-destructive SQLite `16 -> 17` migration while leaving Notes navigation UI changes (`Stage 3C`), backup/export schema changes for folders, and retirement of `notes_custom_folders` explicitly out of scope.

---

## Decision

1. **Dedicated `NotesFolders` Table & Authoritative `Notes.folderId` Foreign Key:**
   - Added `NotesFolders` (`notes_folders`) in `flutter_app/lib/data/database/tables.dart` with columns:
     - `id` (`TEXT PRIMARY KEY`),
     - `name` (`TEXT`, trimmed display name preserving capitalization),
     - `parent_id` (`TEXT REFERENCES notes_folders(id) ON DELETE RESTRICT`, nullable root marker),
     - `sort_order` (`INTEGER DEFAULT 0`),
     - `is_system` (`INTEGER DEFAULT 0`),
     - `created_at` (`INTEGER`),
     - `updated_at` (`INTEGER`),
     - plus index `idx_notes_folders_parent_sort` on `(parent_id, sort_order)`.
   - Added nullable `folderId` (`folder_id TEXT REFERENCES notes_folders(id) ON DELETE SET NULL`) to `Notes` with index `idx_notes_folder_id`.
   - Retained `Notes.category` untouched during this transition for backward compatibility without synchronizing `category` to leaf folder names, because identical folder names can exist under different parent folders. `folderId` is the sole authoritative folder relationship.

2. **Four Protected Built-In Root Folders:**
   - Deterministic IDs in `BuiltInNoteFolderIds`: `folder-general` (`General`), `folder-reference` (`Reference`), `folder-reflection` (`Reflection`), `folder-learning` (`Learning`), seeded on `onCreate` and during `v16 -> v17` migration with `isSystem: true`.
   - Built-in system folders are protected against rename, move, and delete operations (`NoteFolderTree.canRenameFolder` / `canMoveFolder` / `canDeleteFolder`).

3. **Transactional, Idempotent Drift Migration `16 -> 17`:**
   - Creates `notes_folders` and `notes.folder_id` idempotently (`_createTableIfMissing`, `_addColumnIfMissing`, `_createV17NotesFolderIndices`).
   - Seeds the four built-in root folders (`insertOrIgnore`).
   - Safely parses `app_settings['notes_custom_folders']` (tolerating malformed JSON without losing folders or aborting migration) and keeps `notes_custom_folders` intact during transition.
   - Reads `SELECT DISTINCT category FROM notes` across active, archived, and trashed notes, creating deterministic root folders (`folder-legacy-<utf8-hex>`) so distinct existing custom folder names (e.g., `work_notes` vs `work notes`, or `Work` vs `work`) are never silently merged.
   - Backfills `notes.folder_id` while preserving all note IDs, content, `category`, flags (`isFavorite`, `isPinned`, `isArchived`, `isTrashed`), links (`projectId`, `goalId`, `linkedModule`, `linkedId`), and timestamps, and verifies `PRAGMA foreign_key_check` prior to commit.

4. **Pure-Dart Domain Models & Minimal Repository Support:**
   - `flutter_app/lib/domain/notes/note_folder_models.dart` (`BuiltInNoteFolderIds`, `NoteFolderEntity`) and `note_folder_tree.dart` (`NoteFolderTree` iterative `buildTree`, `getAncestors`, `getBreadcrumbPath`, `flattenTree`, `getDescendants`, `getDescendantIds`, `wouldCreateCycle`, case-insensitive `isSiblingNameUnique`, system-folder guards).
   - `INotesFolderRepository` in `note_contracts.dart` implemented alongside `INotesRepository` on `DriftNotesRepository` (`getFolders`, `getFolderById`, `getNotesInFolder`, transactional `createFolder`, `renameFolder`, `moveFolder`, `deleteFolder`, `assignNoteToFolder`).

---

## Justification

- A dedicated relational `notes_folders` table with `parent_id` self-reference and `Notes.folder_id` foreign key supports arbitrary nesting depth and non-colliding sibling names under different parents.
- Keying legacy custom folder IDs on exact UTF-8 hex bytes (`folder-legacy-<hex>`) prevents silent collisions/merges during migration while keeping migration deterministic and idempotent.
- Separating domain tree helpers into pure Dart keeps `flutter_app/lib/domain/` free of Flutter/Drift dependencies and allows iterative (non-recursive) traversal for arbitrarily deep folder trees.

---

## Migration Strategy & Backward Compatibility (`ADR-007`)

1. **Database Schema `v16 -> v17`:** Transactional, idempotent `if (from < 17)` step in `AppDatabase.migration.onUpgrade`. `AppDatabase.schemaVersion`, `shared_foundation/schema_contracts.json`, and `scripts/migration_compatibility_baseline.json` advance to `17`.
2. **Snapshots & Backups:** Historical snapshots (`databaseSchemaVersion: 1..17` in format v1; `9..17` in format v2; omitted defaults intact) remain fully supported; `>= 18` fails closed with `unsupportedFutureSchema`. Backup/export payloads preserve `Note.category` and omit folder-tree backup extensions until a dedicated Stage 3C/3D stage authorizes them.
3. **Transition Coexistence:** `notes_custom_folders` remains preserved in `app_settings`, and `NotesController` / Notes UI keep existing flat `category` flows until Stage 3C.

---

## Affected Consumers

- **Canonical Contracts & Governance:** `shared_foundation/schema_contracts.json`, `scripts/migration_compatibility_baseline.json`, generated `src/domain/sharedFoundation.ts`, `flutter_app/lib/core/shared_foundation*.dart`.
- **Flutter Data & Domain:** `flutter_app/lib/data/database/tables.dart`, `flutter_app/lib/data/database/app_database.dart`, `flutter_app/lib/core/snapshot_version_policy.dart`, `flutter_app/lib/data/database/database_persistence_coordinator.dart`, `flutter_app/lib/services/backup/encryption_backup_service.dart`, `flutter_app/lib/domain/notes/note_folder_models.dart`, `flutter_app/lib/domain/notes/note_folder_tree.dart`, `flutter_app/lib/domain/notes/note_models.dart`, `flutter_app/lib/domain/notes/note_contracts.dart`, `flutter_app/lib/data/repositories/notes_repository.dart`, `flutter_app/lib/application/notes/notes_controller.dart`.
- **Web Policy Parity:** `src/domain/snapshotVersionPolicy.ts`, `src/services/sharedStateBridge.ts`.

---

## Consequences & Trade-Offs

- **Positive:** Arbitrary nested folder structure with relational integrity, deterministic built-in roots, lossless migration of legacy custom folders, and zero UI disruption during the data-model stage.
- **Trade-Off:** Pre-v17 binaries fail closed on v17 SQLite files (`UnsupportedDatabaseVersionException`) and v17 snapshots (`unsupportedFutureSchema`). Because this container has no Flutter/Dart SDK, `flutter pub run build_runner build` (`app_database.g.dart`), `flutter analyze`, and `flutter test` must execute in CI.

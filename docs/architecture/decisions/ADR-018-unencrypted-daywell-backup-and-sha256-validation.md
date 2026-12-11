# ADR-018: Removal of Backup Encryption and Adoption of Unencrypted `.daywell` (v2) with Canonical SHA-256 Validation

- **Status:** `accepted` *(CI pending — `flutter analyze` and `flutter test` require Flutter SDK outside this container; Web Node tests and governance checks verified locally)*
- **Date / Version:** 2026-12-11 / Authorized Backup Simplification Stage (`.daywell` `format_version = 2`)
- **Affected Docs:** [`PROJECT_CONSTITUTION.md`](../../../PROJECT_CONSTITUTION.md), [`docs/architecture/overview.md`](../overview.md), [`docs/architecture/data-and-persistence.md`](../data-and-persistence.md), [`docs/architecture/module-boundaries.md`](../module-boundaries.md), [`docs/architecture/ui-design-system.md`](../ui-design-system.md), [`docs/architecture/cross-platform-parity.md`](../cross-platform-parity.md)

---

## Context

Daywell previously wrapped exported `.daywell` database backups in a passphrase-based PBKDF2-HMAC-SHA256 (100,000 iterations) + AES-GCM-256 encrypted envelope (`format: "personal_mgmt_encrypted_backup"`, `format_version: 1`) implemented in `EncryptionBackupService` (Flutter) and `src/domain/backupCrypto.ts` (Web). During the current development stage, the product owner explicitly authorized removing backup encryption and decryption completely in favor of a simple, fast, reliable, unencrypted backup and restore workflow across all persisted modules (Notes and nested folders with canonical AppFlowy Document JSON, Tasks and DailyPlanningEntries, Projects and tracking records, Calendar, Daily Rhythm, Finance double-entry records, Reminders, Inbox, and Settings) while retaining full fail-closed structural/integrity validation, pre-backup/pre-restore pending Notes flush, SQLite cold quarantine, 8-step rollback, and explicit rejection of obsolete encrypted backups.

---

## Decision

1. **Complete Removal of Backup Encryption & Decryption:**
   - Removed `EncryptionBackupService` (`flutter_app/lib/services/backup/encryption_backup_service.dart`) and `src/domain/backupCrypto.ts`, along with all passphrase inputs, password confirmation toggles, PBKDF2 key derivation, AES-GCM-256 encryption/decryption routines, and `cryptography: ^2.7.1` from `flutter_app/pubspec.yaml` (no other module depended on `package:cryptography`).
   - Retained `flutter_secure_storage: ^9.0.0`, `AppSettingsBackupPolicy` / `EXCLUDED_SETTING_PREFIXES` secret/device filtering, local-only `SmsDraftsTable`, SQLite corruption checks, quarantine/rollback, and non-backup security untouched.

2. **Canonical Unencrypted `.daywell` Envelope (`format_version: 2`):**
   - Implemented `DaywellBackupService` (`flutter_app/lib/services/backup/daywell_backup_service.dart`) + pure-Dart `Sha256Digest` (`flutter_app/lib/core/crypto/sha256_digest.dart`) and `src/domain/backupEnvelope.ts` (Web).
   - Export format:
     ```json
     {
       "header": {
         "format": "daywell_unencrypted_backup",
         "format_version": 2,
         "app_version": "1.0.2+3",
         "schema_version": 5,
         "created_at_utc": "<ISO-8601 UTC>",
         "checksum_sha256": "<64-char lowercase hex>"
       },
       "snapshot": { ... }
     }
     ```
   - `checksum_sha256` is the SHA-256 digest of the UTF-8 encoding of recursively sorted-key compact canonical JSON (`canonicalJsonEncode(snapshot)`), verified deterministically across both Dart and TypeScript before snapshot validation or DB mutation.

3. **Explicit Fail-Closed Rejection of Legacy Encrypted Backups (`format_version: 1`):**
   - Per the authorized retirement of encrypted `.daywell` `format_version: 1` (constituting an explicit deprecation decision under [ADR-007](./ADR-007-mandatory-backward-compatibility.md) and `PROJECT_CONSTITUTION.md` §2.11 / §3), no hidden decryption fallback is retained.
   - Both platforms detect legacy encrypted payloads (`ciphertext_base64`, `header.format == "personal_mgmt_encrypted_backup"`, or presence of `kdf`, `salt_base64`, `nonce_base64`, `mac_base64`, or `iterations` in `header`) prior to checksum checks, quarantine, or storage mutation, failing closed with `BackupFailureKind.unsupportedEncryptedBackup` (Dart) / `'unsupported_encrypted_backup'` (TypeScript) and an explicit user message stating that old encrypted PBKDF2/AES-GCM backups are obsolete and no longer restorable.

4. **Preservation of Snapshot Validation, Recovery & Notes Lifecycle Invariants:**
   - Flutter `BackupView`, `AppStateManager` (`exportBackup`, `restoreFromBackup`, `restoreFromBackupDetailed`, `restoreBackupInRecovery`, `restoreBackupInRecoveryDetailed`), and Web `SharedStateBridge` (`unwrapEnvelopeOrSnapshot`) validate envelope headers, canonical SHA-256 digests, and `SnapshotVersionPolicy` bounds (`schemaVersion: 4..9`, `snapshotFormatVersion: 1..2`, `databaseSchemaVersion: 1..17` on Flutter, `version: 3` on `backupEnvelope.ts`) **before** closing, quarantining, or mutating storage.
   - Pending active Notes edits continue to flush via `flushPendingNotesEdits` before backup export and drain before restore; `_restoreBackupInRecoveryInternal` disposes `inboxController` prior to closing the SQLite database so Drift streams close cleanly before file quarantine; open Notes editors reload via `databaseEpoch` / `reloadEpoch` (`fromRestore: true`) or clear removed notes safely.

---

## Alternatives Considered

1. **Retain optional read-only decryption for legacy v1 `.daywell` backups:** Rejected because the authorization explicitly forbids retaining hidden decryption compatibility code and requires removing `package:cryptography` and PBKDF2/AES-GCM backup handling completely.
2. **Export raw unwrapped `snapshot` JSON without an envelope header:** Rejected because retaining the `daywell_unencrypted_backup` (`format_version: 2`) envelope preserves `app_version`, `schema_version`, `created_at_utc`, canonical `checksum_sha256` tamper detection, and unambiguous separation from obsolete v1 encrypted envelopes.

---

## Consequences & Trade-Offs

- **Positive:** Immediate 1-tap backup export and fast restore with zero PBKDF2 CPU stalls, deterministic SHA-256 integrity checks across Flutter and Web, explicit fail-closed messaging on old encrypted backups, and removal of the `cryptography` package from Flutter builds.
- **Trade-Off:** Exported `.daywell` files contain plaintext JSON (including Notes, Tasks, Calendar, and Finance records) and rely on device/transport security rather than file-level encryption; backups created under the retired encrypted `format_version: 1` specification cannot be restored in this release.
- **Verification Scope:** Web `backupEnvelope.ts`, `SharedStateBridge`, TypeScript unit suites, `npm run check-ui`, `npm run check-architecture`, `npm run lint`, and `npm run build` execute locally; Flutter/Dart runtime tests (including `stage_n64_appflowy_shell_and_backup_flush_test.dart` Test 13) require Flutter SDK in CI/developer workstation.

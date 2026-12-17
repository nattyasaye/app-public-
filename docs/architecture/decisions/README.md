# Daywell — Architectural Decision Records (ADRs)

This directory holds Daywell's permanent record of significant architectural, data, persistence, and UI/design decisions.

---

## ADR Governance Rules

1. **Immutability & Supersession:** Accepted ADRs are never silently overwritten to erase history. When a decision changes, add a new ADR (`ADR-NNN-...`) and update the prior ADR's status to `superseded` with a link to its replacement.
2. **Accurate Status Discipline:**
   - Record **only** genuinely approved and established technical/product commitments as `accepted`.
   - Record unresolved cross-platform gaps, speculative sync choices, or unapproved architectural shifts as `proposed`.
3. **Mandatory Same-Stage Updates:** Any future stage introducing or altering an architectural commitment MUST create or update the relevant ADR alongside the affected `/docs/architecture/*.md` document in the same stage.

---

## ADR Index

| ID | Title | Status | Date / Stage | Scope |
| :--- | :--- | :---: | :--- | :--- |
| [ADR-001](./ADR-001-offline-first-dual-persistence.md) | Offline-First Architecture with Dual Local Persistence *(Browser `localStorage` / Web Preview aspects superseded by [ADR-020](./ADR-020-retire-web-preview-flutter-sole-app.md))* | **accepted** | Governance Stage 1 | Core Architecture, Data, Privacy |
| [ADR-002](./ADR-002-shared-foundation-single-source-of-truth.md) | Canonical Shared Foundation & Deterministic Generation Pipeline *(TS / CSS targets retired by [ADR-020](./ADR-020-retire-web-preview-flutter-sole-app.md))* | **accepted** | Governance Stage 1 | Tokens, Schemas, Rules, Vectors |
| [ADR-003](./ADR-003-finance-v7-double-entry-and-etb-isolation.md) | Finance v7 Double-Entry Ledger, Integer Cents & Stage 2.2 ETB Isolation | **accepted** | Governance Stage 1 | Finance Domain, Migrations |
| [ADR-004](./ADR-004-backward-compatibility-deferred.md) | Pre-Release Backward Compatibility Deferral Policy *(Superseded by [ADR-007](./ADR-007-mandatory-backward-compatibility.md))* | **superseded** | Governance Stage 1 | Constitution, Schemas, Prototypes |
| [ADR-005](./ADR-005-canonical-ui-authority-and-parity.md) | Canonical 5-Level UI Source-of-Truth Hierarchy & Equivalent Cross-Platform Parity *(Web Preview parity superseded by [ADR-020](./ADR-020-retire-web-preview-flutter-sole-app.md); visual supersession under accepted [ADR-021](./ADR-021-ios-design-principles-ui-migration.md) applies initially to the Finance-only pilot, expanding only upon explicit owner approval)* | **accepted** | Governance Stage 1 | Flutter UI, Assets |
| [ADR-006](./ADR-006-unresolved-cross-platform-parity-and-sync.md) | Unresolved Cross-Platform Parity Gaps, Backup Alignment, Calendar UI & R8 Shrinking *(Web parity gaps closed by [ADR-020](./ADR-020-retire-web-preview-flutter-sole-app.md))* | **proposed** | Governance Stage 1 | Pending Future Stages |
| [ADR-007](./ADR-007-mandatory-backward-compatibility.md) | Mandatory Forward-Going Backward Compatibility Policy *(Supersedes [ADR-004](./ADR-004-backward-compatibility-deferred.md))* | **accepted** | Governance Amendment (2026-11-15) | Schemas, Backups, Snapshots, Contracts |
| [ADR-008](./ADR-008-retire-account-isactive-and-schema-v8.md) | Retire `Account.isActive` in Favor of `isArchived` and Advance Schema to Version 8 | **accepted** | Governance Stage 3.4.4.1 (2026-11-16) | Schemas, Accounts, Reminders, Migrations |
| [ADR-009](./ADR-009-projects-stage1-tracking-foundation-and-schema-v9.md) | Projects Stage 1 Composable Tracking Foundation and Schema v9 | **accepted** | Projects Stage 1 (2026-11-17) | Projects, Schemas, Persistence, Parity |
| [ADR-010](./ADR-010-projects-stage3-portable-project-package.md) | Projects Stage 3 Portable `.daywellproject` Package Import & Export | **accepted** | Projects Stage 3 (2026-11-17) | Projects, Portability, Parity |
| [ADR-011](./ADR-011-flexible-sms-splitting-and-schema-v16.md) | Flexible SMS Transaction Splitting, Optional Unassigned Receivables, and Schema Version 16 | **accepted** | 2026-12-06 (`schemaVersion = 16`) | Finance, SMS, Schema, Parity |
| [ADR-012](./ADR-012-unified-android-notification-foundation.md) | Unified Android Notification Foundation, Permission Diagnostics & Preferences | **accepted** *(CI pending)* | Stage N1 (2026-12-07) | Notifications, Android Bridge, Settings, Parity |
| [ADR-013](./ADR-013-tasks-calendar-notification-integration.md) | Tasks and Calendar Notification Integration via Centralized Coordinator | **accepted** *(CI pending)* | Stage N2 (2026-12-07) | Notifications, Tasks, Calendar, Parity |
| [ADR-014](./ADR-014-finance-daily-reminder-and-sms-draft-notifications.md) | Finance Daily Reminder & SMS Draft Notifications | **accepted** *(CI pending)* | Stage N3 (2026-12-07) | Notifications, Finance, SMS Drafts, Parity |
| [ADR-015](./ADR-015-daily-rhythm-notification-integration.md) | Daily Rhythm Notification Integration | **accepted** *(CI pending)* | Stage N4 (2026-12-07) | Notifications, Daily Rhythm, Settings, Parity |
| [ADR-016](./ADR-016-final-notification-lifecycle-and-reliability.md) | Final Notification Lifecycle, Reliability & Cross-Module Hardening | **accepted** *(CI pending)* | Stage N5 (2026-12-07) | Notifications, Lifecycle, Recovery, Parity |
| [ADR-017](./ADR-017-notes-nested-folders-and-schema-v17.md) | Notes Nested Folder Data Model and Schema Version 17 | **accepted** *(CI pending)* | Notes Stage 3B (2026-12-08) | Notes Folders, Schema v17, Migrations |
| [ADR-018](./ADR-018-unencrypted-daywell-backup-and-sha256-validation.md) | Removal of Backup Encryption and Unencrypted `.daywell` (`format_version: 2`) with Canonical SHA-256 Validation | **accepted** *(CI pending)* | Backup Simplification (2026-12-11) | Backups, Integrity, Parity, Constitution |
| [ADR-019](./ADR-019-people-balances-schema-v18.md) | People & Balances Schema v18, Backup/Restore, and Portability Foundation | **accepted** *(CI pending)* | Stage P3 (`schemaVersion = 18`, 2026-12-11) | Parties, Debts, Migrations, Portability |
| [ADR-020](./ADR-020-retire-web-preview-flutter-sole-app.md) | Complete Retirement of Google AI Studio Web Preview and Consolidation on Flutter Android | **accepted** *(Flutter CI pending)* | Stage 3B.7 (`schemaVersion = 18`, 2026-12-15) | Repository Architecture, Tooling, Flutter Android |
| [ADR-021](./ADR-021-ios-design-principles-ui-migration.md) | iOS Design Principles UI Migration *(Finance-Only Pilot Initial Scope; Stage 1.7: `flutter_slidable: 4.0.3` pinned pending CI/APK check, `pull_down_button` not added)* | **accepted** | iOS UI Migration Stage 0.1 (Owner-accepted 2026-12-17) | Flutter Android Finance Pilot UI, Tokens, Additive Primitives, Deferred Global Expansion |

---

## Standard ADR Template

Every new ADR added to this directory MUST include these sections:

- **Title:** `# ADR-NNN: Short Decision Title`
- **Metadata Block:**
  - `Status:` `proposed` | `accepted` | `superseded` | `deprecated`
  - `Date / Version:` ISO date or milestone reference (`schemaVersion`, stage)
  - `Affected Docs:` Links to impacted `/docs/architecture/*.md` files & `PROJECT_CONSTITUTION.md`
- **Context:** The forces, constraints, and verified problem statement.
- **Decision:** Concrete architectural rule or unresolved proposal.
- **Alternatives Considered:** Viable options evaluated and why they were rejected or deferred.
- **Consequences & Trade-Offs:** Positive outcomes, maintenance costs, risks, and follow-up obligations.

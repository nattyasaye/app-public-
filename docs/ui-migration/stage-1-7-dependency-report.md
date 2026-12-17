# Stage 1.7 Completion Report — Approved Dependency Evaluation & Addition (Finance-Only UI Pilot)

> **Date:** 17 December 2026  
> **Stage:** `1.7` — Approved Dependency Addition (`ADR-021`, `Status: accepted` 2026-12-17)  
> **Scope:** Dependency-only evaluation of the two pre-approved packages (`flutter_slidable` and `pull_down_button`). Zero UI feature implementation, zero widget/screen imports, zero design-token/theme/domain/database changes, and zero non-approved dependencies added.  
> **Flutter CI Status:** Flutter, Dart, and Android SDKs are unavailable in this local container (and `flutter_app/pubspec.lock` is not committed in the repository); static `pub.dev` API, upstream source/tarball, and licence inspections ran alongside local Node.js governance checks (`npm run lint`), while `flutter pub get` (`pubspec.lock` resolution), `flutter analyze`, `flutter test`, and Android release APK size delta measurement remain **CI-pending / unmeasured**.

---

## 1. Repository Flutter & Dart Baseline

Static inspection of repository configuration established the following baseline prior to modifying any dependency:

1. **Declared SDK Constraints (`flutter_app/pubspec.yaml`):**
   - `environment.sdk`: `">=3.6.0 <4.0.0"`
   - `environment.flutter`: `">=3.32.0"`
2. **CI Pinned Flutter Toolchain (`.github/workflows/android.yml`):**
   - `subosito/flutter-action@v2` with `flutter-version: '3.32.8'`, `channel: 'stable'`.
3. **Lockfile & Version-Management Files:**
   - `flutter_app/pubspec.lock` is **not committed** in the repository (`flutter pub get` resolves dependencies in CI).
   - No `.fvmrc`, `.tool-versions`, or `.flutter-version` files exist at the repository root or under `flutter_app/`.
   - `flutter_app/.flutter-plugins-dependencies` is a historical generated snapshot (`"version":"3.24.5"`, `2026-12-03`) and is superseded by `pubspec.yaml` (`>=3.32.0`) and `.github/workflows/android.yml` (`3.32.8`).
4. **Existing Dependency Tree (`flutter_app/pubspec.yaml`):**
   - Direct runtime dependencies (`16`): `flutter`, `flutter_localizations`, `drift`, `drift_flutter`, `sqlite3_flutter_libs`, `path_provider`, `path`, `uuid`, `flutter_riverpod`, `riverpod_annotation`, `material_color_utilities`, `intl`, `appflowy_editor`, `markdown`, `flutter_secure_storage`, `flutter_local_notifications`, `timezone`, `share_plus` (plus SDK entries).
   - Direct dev dependencies (`5`): `flutter_test`, `flutter_lints`, `drift_dev`, `build_runner`, `riverpod_generator`.
   - Third-party notices live at repository root [`THIRD_PARTY_NOTICES.md`](../../THIRD_PARTY_NOTICES.md) (there is no `flutter_app/THIRD_PARTY_NOTICES.md`).

---

## 2. Package Evaluation Summary

| Package | Decision | Pinned Version | Licence | Compatible with Flutter `>=3.32.0` / CI `3.32.8` & Dart `>=3.6.0 <4.0.0`? | Blocking Issue / Notes |
| :--- | :---: | :---: | :--- | :---: | :--- |
| **`flutter_slidable`** | **Added** *(CI verification & APK size delta pending)* | **`4.0.3`** (exact) | **MIT License** (`Copyright (c) 2018 Romain Rastel`) | **Yes** (`4.0.3` declares `sdk: >=3.6.0 <4.0.0`, `flutter: >=3.27.0`; `5.2.0` requires Flutter `>=3.47.0` / Dart `^3.13.0`) | Zero external transitive dependencies; `flutter pub get`, `flutter analyze`, `flutter test`, and APK delta pending CI. |
| **`pull_down_button`** | **Not Added** | `—` | **The MIT License (MIT)** (`Copyright (c) 2022 https://github.com/notDmDrl`) | Statically compatible on `0.10.2` (`sdk: >=3.3.0 <4.0.0`, `flutter: >=3.19.0`), **blocked on maintenance & ADR-021 compliance** | Officially **`Discontinued`** on `pub.dev` (`replacedBy: cupertino_ui`); `0.10.2` source defaults font fallbacks to `'SF Pro'` and checkmarks to `CupertinoIcons.checkmark` (while `cupertino_icons` was rejected in Stage 1.5). |

---

## 3. Detailed Package Evaluations

### 3.1 `flutter_slidable` — **Added (`4.0.3`, exact pin)**

1. **Release & SDK Compatibility Evidence (`pub.dev/api/packages/flutter_slidable`):**
   - **Latest available release:** `5.2.0` (published `2026-11-01T19:28:29Z`), declaring `sdk: "^3.13.0"`, `flutter: ">=3.47.0"`, and `dependencies: { flutter: sdk, material_ui: ^1.0.0 }`. **Incompatible** with Daywell's `sdk: ">=3.6.0 <4.0.0"`, `flutter: ">=3.32.0"`, and CI `3.32.8`.
   - **Newest compatible release:** **`4.0.3`** (published `2025-09-27T14:58:49Z`), declaring `environment: { sdk: ">=3.6.0 <4.0.0", flutter: ">=3.27.0" }`.
   - **Compatibility with existing project:** Satisfies Daywell's declared Dart and Flutter constraints without upgrading Flutter, Dart, or any unrelated dependency. `CHANGELOG.md` confirms `4.0.0` updated `withOpacity` calls to `withValues` and `4.0.1`–`4.0.3` shipped targeted bug fixes (`auto_close_behavior`, `actionPaneConfigurator`, dismissal `#537`).
2. **Licence & Attribution Evidence:**
   - **pub.dev score & license page:** `https://pub.dev/packages/flutter_slidable/license` (`tags: ["license:mit", "license:fsf-libre", "license:osi-approved"]`).
   - **Upstream GitHub repository & `4.0.3` tarball `LICENSE`:** `https://raw.githubusercontent.com/letsar/flutter_slidable/master/LICENSE` and `LICENSE` extracted directly from `flutter_slidable-4.0.3.tar.gz` both confirm **MIT License**, `Copyright (c) 2018 Romain Rastel`.
   - Recorded in [`THIRD_PARTY_NOTICES.md`](../../THIRD_PARTY_NOTICES.md).
3. **Direct & Transitive Dependency Inspection (`flutter_slidable-4.0.3.tar.gz`):**
   - `pubspec.yaml` runtime `dependencies`: **only `flutter: { sdk: flutter }`** (`0` third-party runtime packages, `0` transitive external packages).
   - `lib/` imports inspected across all 18 Dart files: strictly `dart:math`, `package:flutter/{gestures,material,rendering,scheduler,widgets}.dart`, and internal `flutter_slidable` files.
   - **Zero** native Android/iOS platform plugins, **zero** Android permissions, **zero** `cupertino_icons` / `CupertinoIcons` references, and **zero** SF Pro font references.
4. **Maintenance & Risk Notes:**
   - Marked **Flutter Favorite** on `pub.dev` (`150/160` pub points, `6,152` likes).
   - `4.0.3` is on the previous `4.x` major branch (`5.x` moved to Flutter `>=3.47.0` and added `material_ui: ^1.0.0`), and the upstream GitHub repo did not push a `v4.0.3` tag (`v4.0.2` is tagged, while `4.0.3` is published intact on `pub.dev`). Pinning exact `4.0.3` prevents unexpected `4.x`/`5.x` drift.
   - Local Flutter/Dart resolution and static analysis could not run because Flutter is absent in this container; CI confirmation is required.

### 3.2 `pull_down_button` — **Not Added**

1. **Release & SDK Compatibility Evidence (`pub.dev/api/packages/pull_down_button`):**
   - **Latest published release:** `0.10.2` (published `2024-09-30T18:48:47Z`), declaring `sdk: ">=3.3.0 <4.0.0"`, `flutter: ">=3.19.0"`. (An unpublished `1.0.0-beta.0` on GitHub `main` raises `sdk: ">=3.7.0 <4.0.0"` and `meta: ^1.17.0`.)
2. **Licence Evidence:**
   - **pub.dev license page, GitHub `LICENSE`, & `0.10.2` tarball `LICENSE`:** **The MIT License (MIT)**, `Copyright (c) 2022 https://github.com/notDmDrl`. (License itself is permissive.)
3. **Direct & Transitive Dependency Inspection (`pull_down_button-0.10.2.tar.gz`):**
   - `pubspec.yaml` runtime `dependencies`: `flutter: { sdk: flutter }` and `meta: ^1.11.0` (a pure Dart SDK annotation package with zero native plugins or permissions).
4. **Reasons Package Failed Stage 1.7 Checks (Why Not Added):**
   - **Officially Discontinued (`pub.dev` & Upstream GitHub):** `pub.dev` API reports `isDiscontinued: true`, `replacedBy: cupertino_ui`, and `tags: ["is:discontinued", "is:unlisted"]`. Upstream `README.md` explicitly warns: *"This package is discontinued and will no longer receive any updates. Replacement is available in Flutter since stable version 3.44 - `CupertinoMenuAnchor`."*
     - `CupertinoMenuAnchor` requires Flutter `3.44+` (unavailable on Daywell's pinned `3.32.8`), and `cupertino_ui` is **unapproved** and must not be substituted.
   - **Conflicts with `ADR-021` §3 & Stage 1.5 Icon Decision:** Static inspection of `pull_down_button-0.10.2.tar.gz` reveals:
     - `lib/src/theme/_fonts.dart` defines default `kFontFamilyFallback` referencing `'.SF Pro Text'`, `'.SF Pro Display'`, `'SF Pro'`, `'SF Pro Text'` (`ADR-021` §3 prohibits referencing SF Pro font families).
     - `lib/src/theme/item_theme.dart:271` defaults `checkmark` to `CupertinoIcons.checkmark` (`flutter_app/pubspec.yaml` intentionally omits `cupertino_icons` per Stage 1.5 / `ADR-021` "No SF Symbols", risking missing-glyph boxes unless overridden in every menu theme/item).
5. **Recommended Built-In Flutter Alternative (Not Implemented in Stage 1.7):**
   - Build Stage 3 pull-down/anchor menu components using Flutter's built-in `MenuAnchor`, `PopupMenuButton`, or `showMenu` / custom `OverlayEntry` (`CompositedTransformTarget` + `CompositedTransformFollower`) styled with `DaywellFinanceTheme` tokens (`groupedElevatedBackground`, `separator`, `DaywellTypography`, `DaywellIcons`). This adds zero external dependencies, avoids discontinued code, and complies with `ADR-021` §3 without upgrading Flutter `3.32.8`.

---

## 4. Files Changed

- **Modified:** `flutter_app/pubspec.yaml` — pinned `flutter_slidable: 4.0.3` exact under `# UI & Design System`; all other dependencies and SDK constraints unchanged.
- **Modified:** `THIRD_PARTY_NOTICES.md` — broadened title/intro to cover Flutter Android UI migration dependencies (`ADR-021` §7 item 10) and recorded the MIT License and copyright notice for `flutter_slidable` (`4.0.3`).
- **Modified:** `docs/architecture/decisions/ADR-021-ios-design-principles-ui-migration.md` — recorded Stage 1.7 package evaluation outcomes in §5 and updated §6 Tension #6, preserving all other accepted decisions intact.
- **Modified:** `docs/architecture/decisions/README.md` — updated the `ADR-021` index row summary with the Stage 1.7 dependency outcome.
- **Modified:** `docs/architecture/ui-design-system.md` — updated §6.1 Tension #6 with the Stage 1.7 outcome.
- **Modified:** `docs/ui-migration/finance-pilot-track.md` — updated Stage 1.7 status and execution summary (Stages `2+` remain `Planned` / `Deferred`).
- **Created:** `docs/ui-migration/stage-1-7-dependency-report.md` — this Stage 1.7 report.
- **Not Created / Missing Tooling:** `flutter_app/pubspec.lock` was **not** hand-written because Flutter/Dart tooling is unavailable locally to generate it via `flutter pub get`.

---

## 5. Verification, Commands Executed & APK Size Status

### Executed Locally (Node.js 22 Container)

| Command / Check | Outcome | Notes |
| :--- | :---: | :--- |
| `which flutter dart` | Not installed | Confirmed Flutter/Dart/Android SDKs are unavailable in this container. |
| `pub.dev` API + GitHub + tarball inspection (`pull_down_button` `0.10.2`, `flutter_slidable` `4.0.3`) | **Passed (Static)** | Verified published versions, SDK/Flutter bounds, `isDiscontinued`, MIT `LICENSE` texts, and source `import` / font / icon references. |
| `npm run lint` (`check-foundation && check-architecture && check-migrations && check-ui && npm test`) + `compile_applet` | **Passed** *(on final edits)* | Verified `flutter_app/pubspec.yaml` isolation, architecture boundaries, Shared Foundation, SQLite v18 migration checks, UI consistency, and all 23 Node.js governance tests. |

### Blocked / Pending CI Verification (Flutter & Android SDK Unavailable Locally)

The following checks could **not** execute locally and remain required in `.github/workflows/android.yml` before `flutter_slidable: 4.0.3` is fully CI-verified:

1. `cd flutter_app && flutter pub get` (resolves `flutter_slidable: 4.0.3` and generates `pubspec.lock` in CI).
2. `cd flutter_app && dart format --output=none --set-exit-if-changed lib test`
3. `cd flutter_app && flutter analyze`
4. `cd flutter_app && flutter test`
5. **Android Release APK Size Measurement (`flutter build apk --release --target-platform android-arm64`):**
   - **Baseline APK size:** **Unmeasured** (no pre-Stage-1.7 ARM64 release APK artifact is available locally, and Android/Flutter SDKs are absent).
   - **Post-Stage-1.7 APK size:** **Unmeasured** (blocked by missing Flutter/Android SDKs and release keystore in this container).
   - **APK size delta:** **Unmeasured** — must be measured via `.github/workflows/android.yml` release builds before and after Stage 1.7 using identical build flags (`--release --target-platform android-arm64`).

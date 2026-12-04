# Third-Party Notices & Licensing (Notes Editor Toolchain — Stage N6B.1)

This document records the licensing selections and required notices for the Notes rich-text editor dependencies prepared for Daywell across Flutter Android (`flutter_app/pubspec.yaml`) and React Web (`package.json`). No third-party library source code is copied or modified in this repository.

---

## 1. Flutter Android Dependencies (`flutter_app/pubspec.yaml`)

### `appflowy_editor` (`^6.2.0`)
- **Upstream Repository:** `https://github.com/AppFlowy-IO/appflowy-editor`
- **Package Registry:** `https://pub.dev/packages/appflowy_editor`
- **Upstream Dual License:** Dual-licensed under **Mozilla Public License Version 2.0 (MPL-2.0)** OR **GNU Affero General Public License Version 3 (AGPL-3.0)**.
- **Daywell License Election:** **MPL-2.0** (`https://www.mozilla.org/en-US/MPL/2.0/`).
- **Compliance & Required Notices:**
  - `appflowy_editor` is consumed strictly as an unmodified pub.dev package dependency (no copied or modified library source files in `flutter_app/`).
  - Under MPL-2.0 (Sections 3.1–3.4), Daywell preserves upstream copyright and MPL-2.0 license notices when distributing the compiled application.
  - Because MPL-2.0 is a file-level weak copyleft license, Daywell's own application code remains governed by Daywell's repository terms; if any MPL-2.0 Covered Software file from `appflowy_editor` were ever modified or distributed in source form, those specific MPL-2.0 files would remain licensed under MPL-2.0 with source availability and unmodified notice headers.

### `markdown` (`^7.2.1`)
- **Package Registry:** `https://pub.dev/packages/markdown`
- **License:** **BSD-3-Clause** (Dart Team).
- **Notice:** Consumed unmodified via pub.dev; BSD-3-Clause copyright notice and disclaimer are retained in distributed binaries/acknowledgements.

---

## 2. React Web Dependencies (`package.json`)

### TipTap v3 (`^3.35.1`)
- **Packages:**
  - `@tiptap/core` (`^3.35.1`)
  - `@tiptap/react` (`^3.35.1`)
  - `@tiptap/starter-kit` (`^3.35.1`)
  - `@tiptap/markdown` (`^3.35.1`)
  - `@tiptap/extension-list` (`^3.35.1` — `TaskList`, `TaskItem` for checklist parity)
  - `@tiptap/extension-table` (`^3.35.1` — `TableKit` for GFM table parity)
  - `@tiptap/pm` (`^3.35.1` — shared ProseMirror peer dependency)
- **Upstream Repository:** `https://github.com/ueberdosis/tiptap`
- **License:** **MIT License** (`https://github.com/ueberdosis/tiptap/blob/main/LICENSE.md`).
- **Notice:** Consumed unmodified via npm; MIT copyright and permission notice are preserved.

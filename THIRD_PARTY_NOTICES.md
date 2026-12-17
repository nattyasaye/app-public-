# Third-Party Notices & Licensing

This document records the licensing selections and required notices for Daywell's third-party **Flutter Android** dependencies (`flutter_app/pubspec.yaml`, including Notes rich-text editor packages and Stage 1.7 UI migration dependencies). Historical React Web TipTap packages listed in Section 2 were **retired in Stage 3B.7** ([ADR-020](./docs/architecture/decisions/ADR-020-retire-web-preview-flutter-sole-app.md)) when the Web Preview was removed. No third-party library source code is copied or modified in this repository.

---

## 1. Active Flutter Android Dependencies (`flutter_app/pubspec.yaml`)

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

### `flutter_slidable` (`4.0.3`, pinned exact)
- **Upstream Repository:** `https://github.com/letsar/flutter_slidable`
- **Package Registry:** `https://pub.dev/packages/flutter_slidable/versions/4.0.3`
- **License:** **MIT License** (`Copyright (c) 2018 Romain Rastel`).
- **Compliance & Required Notices:**
  - Consumed strictly as an unmodified pub.dev package dependency (`flutter` SDK only; zero third-party transitive dependencies).
  - Per the MIT License, Daywell retains the following copyright notice and permission notice in distributed binaries/acknowledgements:
    > MIT License
    >
    > Copyright (c) 2018 Romain Rastel
    >
    > Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
    >
    > The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
    >
    > THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

---

## 2. Retired React Web Dependencies (Removed in Stage 3B.7 — `ADR-020`)

### TipTap v3 (`^3.35.1`) — **Deprecated / Removed**
- The `@tiptap/*` packages (`@tiptap/core`, `@tiptap/react`, `@tiptap/starter-kit`, `@tiptap/markdown`, `@tiptap/extension-list`, `@tiptap/extension-table`, `@tiptap/pm`, MIT License) previously listed in `package.json` for the retired Web Preview were removed in Stage 3B.7 ([ADR-020](./docs/architecture/decisions/ADR-020-retire-web-preview-flutter-sole-app.md)) and are no longer distributed by Daywell.

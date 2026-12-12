import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import React from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import { DaywellNotesModule, DaywellNote } from '../components/DaywellNotesModule';
import { NoteMarkdownPreview } from '../components/notes/NoteMarkdownPreview';

const REPO_ROOT = process.cwd();

function readRepoFile(relPath: string): string {
  return fs.readFileSync(path.join(REPO_ROOT, relPath), 'utf8');
}

describe('STAGE 5B — NOTES CONTINUOUS READING/EDITING & UI SIMPLIFICATION', () => {
  it('1. Web NoteMarkdownPreview renders clean reading layout and continuous edit prompt without separate Write mode instructions', () => {
    const emptyHtml = renderToStaticMarkup(
      React.createElement(NoteMarkdownPreview, { content: '   ' })
    );
    assert.ok(emptyHtml.includes('Nothing written yet'));
    assert.equal(emptyHtml.includes('Switch to Write'), false);

    const renderedHtml = renderToStaticMarkup(
      React.createElement(NoteMarkdownPreview, {
        content: '# Focus\n\n- [ ] Review specs\n- [x] Ship calendar polish\n\nSee [[Roadmap]].',
        notes: [
          {
            id: 'n-road',
            title: 'Roadmap',
            content: 'Target deliverables',
            notebook: 'Work',
            updatedAt: '2026-09-11T09:00:00Z',
            createdAt: '2026-09-11T09:00:00Z',
          },
        ],
      })
    );
    assert.ok(renderedHtml.includes('Review specs'));
    assert.ok(renderedHtml.includes('Ship calendar polish'));
    assert.ok(renderedHtml.includes('Roadmap'));
  });

  it('2. Web DaywellNotesModule eliminates manual Write/Preview tabs while preserving progressive Filters, Organize & link, and Markdown export', () => {
    const seededNote: DaywellNote = {
      id: 'n-read-1',
      title: 'Architecture Review',
      content: '## Goals\n- [ ] Keep offline saves atomic\nSee [[Quarterly Plan]]',
      notebook: 'Work',
      tags: ['architecture'],
      isPinned: true,
      isArchived: false,
      createdAt: '2026-09-10T08:00:00Z',
      updatedAt: '2026-09-11T08:00:00Z',
    };

    const html = renderToStaticMarkup(
      React.createElement(DaywellNotesModule, {
        notes: [seededNote],
      })
    );

    assert.ok(html.includes('Notes &amp; knowledge'));
    assert.ok(html.includes('All Notes'));
    assert.ok(html.includes('Filters'));
    assert.equal(html.includes('role="tablist" aria-label="Editor mode"'), false);

    const webSrc = readRepoFile('src/components/DaywellNotesModule.tsx');
    assert.equal(webSrc.includes('editorMode'), false);
    assert.ok(webSrc.includes('isEditingBody'));
    assert.ok(webSrc.includes('enterBodyEditing'));
    assert.ok(webSrc.includes('exitBodyEditing'));
    assert.ok(webSrc.includes('pendingScrollRestoreRef'));
    assert.ok(webSrc.includes("if (e.key === 'Escape')"));
    assert.ok(webSrc.includes('textarea.style.height'));
    assert.ok(webSrc.includes('showFilterDrawer'));
    assert.ok(webSrc.includes('showOrganizePanel'));
    assert.ok(webSrc.includes('Organize &amp; link'));
    assert.ok(webSrc.includes('Saved offline'));
    assert.ok(webSrc.includes('Autosaving...'));
    assert.ok(webSrc.includes('600'));
  });

  it('3. Flutter NotesView implements continuous reading/editing, scroll preservation, progressive Organize & link, and strict token compliance', () => {
    const flutterSrc = readRepoFile('flutter_app/lib/ui/screens/notes_view.dart');
    const flutterEditorSurfaceSrc = readRepoFile(
      'flutter_app/lib/ui/widgets/notes/notes_editor_surface.dart'
    );
    const flutterUnifiedEditorSrc = readRepoFile(
      'flutter_app/lib/ui/widgets/notes/daywell_appflowy_note_editor.dart'
    );
    const flutterCombinedSrc = `${flutterSrc}\n${flutterEditorSurfaceSrc}`;

    assert.equal(flutterCombinedSrc.includes('_isEditingBody'), false);
    assert.equal(flutterCombinedSrc.includes('_enterBodyEditing'), false);
    assert.equal(flutterCombinedSrc.includes('_exitBodyEditing'), false);
    assert.ok(flutterCombinedSrc.includes('_dismissBodyFocusAndKeyboard'));
    assert.ok(flutterCombinedSrc.includes('editable: true'));
    assert.ok(flutterCombinedSrc.includes('_editorScrollController'));
    assert.ok(flutterCombinedSrc.includes('_showOrganizePanel'));
    assert.ok(flutterCombinedSrc.includes("'Organize & link'"));
    assert.equal(flutterCombinedSrc.includes("'Edit text'"), false);
    assert.equal(flutterCombinedSrc.includes("'Finish editing'"), false);
    assert.ok(flutterCombinedSrc.includes('Duration(milliseconds: 600)'));
    assert.ok(flutterCombinedSrc.includes("'Saving...'"));
    assert.ok(flutterCombinedSrc.includes("'Saved'"));
    assert.ok(flutterUnifiedEditorSrc.includes("this.emptyReadMessage = 'Nothing written yet.'"));

    // Zero hardcoded hex colors or Colors.* drift across Notes UI modules
    const webSrc = readRepoFile('src/components/DaywellNotesModule.tsx');
    const webPreviewSrc = readRepoFile('src/components/notes/NoteMarkdownPreview.tsx');
    assert.equal(/#[0-9a-fA-F]{3,8}\b/.test(webSrc), false);
    assert.equal(/#[0-9a-fA-F]{3,8}\b/.test(webPreviewSrc), false);
    for (const dartSrc of [flutterSrc, flutterEditorSurfaceSrc, flutterUnifiedEditorSrc]) {
      assert.equal(/Color\(\s*0x/i.test(dartSrc), false);
      assert.equal(/\bColors\.[a-zA-Z0-9_]+/.test(dartSrc), false);
    }
  });

  it('4. Web and Flutter flush pending <600ms note edits on lifecycle hide/backgrounding/unmount', () => {
    const webSrc = readRepoFile('src/components/DaywellNotesModule.tsx');
    assert.ok(webSrc.includes("window.addEventListener('pagehide', flushPendingAutosave)"));
    assert.ok(webSrc.includes("document.addEventListener('visibilitychange', handleVisibilityChange)"));
    assert.ok(webSrc.includes('!isMountedRef.current'));
    assert.ok(webSrc.includes('flushPendingAutosave();'));

    const mainDartSrc = readRepoFile('flutter_app/lib/main.dart');
    assert.ok(mainDartSrc.includes('AppLifecycleState.inactive'));
    assert.ok(mainDartSrc.includes('AppLifecycleState.paused'));
    assert.ok(mainDartSrc.includes('final flush = _flushNotesPendingEdits;'));
  });
});

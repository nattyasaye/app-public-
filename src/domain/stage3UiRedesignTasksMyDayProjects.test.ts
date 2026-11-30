import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';

const REPO_ROOT = process.cwd();

function readRepoFile(...segments: string[]): string {
  return fs.readFileSync(path.join(REPO_ROOT, ...segments), 'utf8');
}

describe('STAGE 3 UI REDESIGN: TASKS, MY DAY & PROJECTS', () => {
  it('1. Web Tasks (DaywellTasksModule.tsx) applies calm card hierarchy, progressive More options disclosure, and linked Project navigation', () => {
    const src = readRepoFile('src', 'components', 'DaywellTasksModule.tsx');

    // Progressive disclosure in task create/edit modal
    assert.ok(src.includes('showTaskFormMoreOptions'));
    assert.ok(src.includes('More options'));
    assert.ok(src.includes('aria-expanded={showTaskFormMoreOptions}'));

    // Essential fields & accessibility labels preserved
    assert.ok(src.includes('aria-label="Task Details"'));
    assert.ok(src.includes('aria-label="Due Date"'));
    assert.ok(src.includes('aria-label="Scheduled Date"'));
    assert.ok(src.includes('aria-label="Sort tasks by"'));

    // Calm card hierarchy: suppress routine medium priority text, cap inline tags to 2 + overflow, remove noisy tagline
    assert.strictEqual(src.includes('Capture first. Organize later.'), false);
    assert.ok(src.includes('.slice(0, 2)'));
    assert.ok(src.includes("task.priority && task.priority !== 'medium'"));

    // Task Details navigates to linked Project
    assert.ok(src.includes('onOpenProject'));

    // Zero hardcoded hex literals
    assert.strictEqual(/#[0-9A-Fa-f]{3,8}\b/.test(src), false);
  });

  it('2. Web My Day (MyDayPlanningView.tsx) tucks Daily Planning History behind disclosure, smart-collapses suggestions, and keeps Daily Rhythm separate', () => {
    const src = readRepoFile('src', 'components', 'tasks', 'MyDayPlanningView.tsx');

    assert.ok(src.includes('const [showHistory, setShowHistory] = useState(false);'));
    assert.ok(src.includes('aria-expanded={showHistory}'));
    assert.ok(src.includes('Daily Planning History'));
    assert.ok(src.includes('planSuggestionsExpanded'));
    assert.ok(src.includes('<DailyTaskReviewCard'));

    // Zero hardcoded hex literals
    assert.strictEqual(/#[0-9A-Fa-f]{3,8}\b/.test(src), false);
  });

  it('3. Web Projects (Workspace, Detail, Milestones, Form, TasksSections) simplify cards & forms while preserving BIM template and export in Detail', () => {
    const workspaceSrc = readRepoFile('src', 'components', 'projects', 'ProjectsWorkspaceView.tsx');
    const detailSrc = readRepoFile('src', 'components', 'projects', 'ProjectDetailView.tsx');
    const milestonesSrc = readRepoFile('src', 'components', 'projects', 'ProjectMilestonesSection.tsx');
    const formSrc = readRepoFile('src', 'components', 'projects', 'ProjectFormModal.tsx');
    const tasksSectionsSrc = readRepoFile('src', 'components', 'projects', 'ProjectTasksSectionsCard.tsx');

    // Workspace card simplified: 1-line description clamp, BIM template & import preserved, per-card export removed
    assert.ok(workspaceSrc.includes('line-clamp-1'));
    assert.ok(workspaceSrc.includes('ProjectImportModal'));
    assert.strictEqual(workspaceSrc.includes('Export project package'), false);

    // Detail screen collapses empty Optional Tracking Blocks & Progress Activity
    assert.ok(detailSrc.includes('Optional Tracking Blocks'));
    assert.ok(detailSrc.includes('showOptionalTracking'));
    assert.ok(detailSrc.includes('Progress Activity ({history.length})'));
    assert.ok(detailSrc.includes('showProgressHistory'));
    assert.ok(detailSrc.includes('aria-expanded={showProgressHistory}'));

    // Milestones removes verbose empty-state prose
    assert.strictEqual(
      milestonesSrc.includes('Add milestones to break this project into clear checkpoints'),
      false
    );

    // Form & Project task modal use More options progressive disclosure
    assert.ok(formSrc.includes('const [showMoreOptions, setShowMoreOptions] = useState(false);'));
    assert.ok(formSrc.includes('More options'));
    assert.ok(formSrc.includes('aria-expanded={showMoreOptions}'));
    assert.ok(tasksSectionsSrc.includes('More options'));

    for (const fileSrc of [workspaceSrc, detailSrc, milestonesSrc, formSrc, tasksSectionsSrc]) {
      assert.strictEqual(/#[0-9A-Fa-f]{3,8}\b/.test(fileSrc), false);
    }
  });

  it('4. Flutter Tasks, My Day & Projects enforce Stage 3 parity, progressive disclosure, and zero raw colors', () => {
    const tasksSrc = readRepoFile('flutter_app', 'lib', 'ui', 'screens', 'tasks_view.dart');
    const myDaySrc = readRepoFile('flutter_app', 'lib', 'ui', 'screens', 'tasks', 'my_day_planning_view.dart');
    const workspaceSrc = readRepoFile('flutter_app', 'lib', 'ui', 'screens', 'projects', 'projects_workspace_tab.dart');
    const detailSrc = readRepoFile('flutter_app', 'lib', 'ui', 'screens', 'projects', 'project_detail_screen.dart');
    const milestonesSrc = readRepoFile('flutter_app', 'lib', 'ui', 'screens', 'projects', 'project_milestones_widget.dart');
    const tasksSectionsSrc = readRepoFile('flutter_app', 'lib', 'ui', 'screens', 'projects', 'project_tasks_sections_widget.dart');
    const formSrc = readRepoFile('flutter_app', 'lib', 'ui', 'screens', 'projects', 'project_form_sheet.dart');

    // TasksView: More options, Task Details -> ProjectDetailScreen navigation, calm tags/priority
    assert.ok(tasksSrc.includes('showMoreOptions'));
    assert.ok(tasksSrc.includes("'More options'"));
    assert.ok(tasksSrc.includes("import 'projects/project_detail_screen.dart';"));
    assert.ok(tasksSrc.includes('ProjectDetailScreen('));
    assert.ok(tasksSrc.includes('task.labels.take(2)'));

    // MyDayPlanningView: collapsed Daily Planning History, smart suggestions, separate DailyTaskReviewCard
    assert.ok(myDaySrc.includes('bool _showHistory = false;'));
    assert.ok(myDaySrc.includes("'DAILY PLANNING HISTORY'"));
    assert.ok(myDaySrc.includes('_planSuggestionsExpanded'));
    assert.ok(myDaySrc.includes('DailyTaskReviewCard'));

    // ProjectsWorkspaceTab: per-card export removed, 1-line description clamp
    assert.strictEqual(workspaceSrc.includes('_exportProject'), false);
    assert.strictEqual(workspaceSrc.includes('project_package_io_service.dart'), false);
    assert.ok(workspaceSrc.includes('maxLines: 1'));

    // ProjectDetailScreen: Optional Tracking Blocks & Progress Activity collapsed by default
    assert.ok(detailSrc.includes('bool _showOptionalTracking = false;'));
    assert.ok(detailSrc.includes("'Optional Tracking Blocks'"));
    assert.ok(detailSrc.includes('bool _showProgressHistory = false;'));
    assert.ok(detailSrc.includes("'Progress Activity (\$progressLogsCount)'"));

    // ProjectMilestonesWidget removes verbose empty-state helper prose
    assert.strictEqual(
      milestonesSrc.includes('Add milestones to break this project into clear checkpoints'),
      false
    );

    // ProjectFormSheet & ProjectTasksSectionsWidget: symmetric More options disclosure
    assert.ok(formSrc.includes('bool _showMoreOptions = false;'));
    assert.ok(formSrc.includes("'More options'"));
    assert.ok(tasksSectionsSrc.includes('showMoreOptions'));
    assert.ok(tasksSectionsSrc.includes("'More options'"));

    // Zero raw Color(0x...) or Colors.* (except Colors.transparent if any) across all 7 Flutter Stage 3 files
    const flutterFiles = [
      tasksSrc,
      myDaySrc,
      workspaceSrc,
      detailSrc,
      milestonesSrc,
      tasksSectionsSrc,
      formSrc,
    ];
    for (const fileSrc of flutterFiles) {
      assert.strictEqual(/Color\(\s*0x/i.test(fileSrc), false);
      const withoutTransparent = fileSrc.replace(/\bColors\.transparent\b/g, '');
      assert.strictEqual(/\bColors\.[A-Za-z0-9_]+/.test(withoutTransparent), false);
    }
  });

  it('5. UI consistency allowlist graduates tasks_view.dart and keeps only 2 legacy Flutter files', () => {
    const allowlist = JSON.parse(readRepoFile('scripts', 'ui_consistency_allowlist.json'));
    assert.ok(allowlist.flutter.forbiddenAllowlistFiles.includes('flutter_app/lib/ui/screens/tasks_view.dart'));
    assert.deepStrictEqual(Object.keys(allowlist.flutter.rawColorsAllowlist).sort(), [
      'flutter_app/lib/ui/screens/backup_view.dart',
      'flutter_app/lib/ui/screens/finance/finance_overview_tab.dart',
    ]);
  });
});

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../application/notes/notes_controller.dart';
import '../../../application/projects/projects_controller.dart';
import '../../../application/tasks/tasks_controller.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../widgets/shared_ui_widgets.dart';
import 'project_form_sheet.dart';
import 'projects_workspace_tab.dart';

/// Standalone Workspace route for Projects so Projects can be opened
/// independently from the shell without living inside a Tasks filter or
/// Settings screen, while still offering quick access to Tasks & Quick Capture.
class ProjectsWorkspaceScreen extends StatelessWidget {
  final ProjectsController projectsController;
  final TasksController? tasksController;
  final NotesController? notesController;
  final VoidCallback onBack;
  final void Function(String noteId)? onOpenNote;
  final VoidCallback? onOpenTasks;
  final VoidCallback? onOpenQuickCapture;
  final VoidCallback? onOpenMore;
  final ({String filter, int nonce})? requestedFilter;

  const ProjectsWorkspaceScreen({
    super.key,
    required this.projectsController,
    required this.onBack,
    this.tasksController,
    this.notesController,
    this.onOpenNote,
    this.onOpenTasks,
    this.onOpenQuickCapture,
    this.onOpenMore,
    this.requestedFilter,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final semantic = context.daywellColors;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final double? adaptiveToolbarHeight = textScale > 1.3
        ? (kToolbarHeight * textScale.clamp(1.0, 2.1)).ceilToDouble()
        : null;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: adaptiveToolbarHeight,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Back',
          onPressed: onBack,
        ),
        title: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'DAYWELL / WORKSPACE',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: DaywellTypography.caption(
                color: semantic.textMuted,
              ).copyWith(fontWeight: FontWeight.w700, letterSpacing: 1.2),
            ),
            Text(
              'Projects',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
        actions: [
          if (onOpenTasks != null)
            Padding(
              padding:
                  const EdgeInsets.only(right: SharedDesignTokens.spacingXs),
              child: DaywellButton(
                label: 'Tasks',
                variant: DaywellButtonVariant.text,
                size: DaywellButtonSize.compact,
                leadingIcon: Icons.check_circle_outline_rounded,
                onPressed: onOpenTasks,
              ),
            ),
          if (onOpenQuickCapture != null)
            DaywellIconButton(
              icon: Icons.flash_on_rounded,
              tooltip: 'Quick Capture',
              semanticLabel: 'Open Quick Capture',
              foregroundColor: colorScheme.primary,
              onPressed: onOpenQuickCapture,
            ),
          if (onOpenMore != null)
            DaywellIconButton(
              icon: Icons.tune_rounded,
              tooltip: 'More & Settings',
              semanticLabel: 'Open More and Settings',
              onPressed: onOpenMore,
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'projects_workspace_new_project_fab',
        onPressed: () {
          unawaited(
            ProjectFormSheet.show(
              context,
              projectsController: projectsController,
              tasksController: tasksController,
            ),
          );
        },
        backgroundColor: colorScheme.primary,
        foregroundColor: colorScheme.onPrimary,
        icon: const Icon(Icons.add),
        label: const Text('New Project'),
      ),
      body: ProjectsWorkspaceTab(
        projectsController: projectsController,
        tasksController: tasksController,
        notesController: notesController,
        onOpenNote: onOpenNote,
        requestedFilter: requestedFilter,
      ),
    );
  }
}

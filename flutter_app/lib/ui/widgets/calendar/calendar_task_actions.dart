import 'dart:async';

import 'package:flutter/material.dart';

import '../../../application/projects/projects_controller.dart';
import '../../../application/tasks/tasks_controller.dart';
import '../../../domain/tasks/task_models.dart';

/// Toggles task completion (with recurrence generation and project section link
/// synchronization) and displays a 4-second Undo snackbar on [context].
Future<void> toggleCalendarTaskWithUndo({
  required BuildContext context,
  required TaskEntity task,
  required TasksController tasksController,
  ProjectsController? projectsController,
  bool Function()? isMounted,
}) async {
  final wasCompleted = task.isCompleted;
  final previousSnapshot = task;
  final messenger = ScaffoldMessenger.of(context);
  final res = await tasksController.toggleTaskWithRecurrence(task.id);

  if (res.updatedTask != null &&
      projectsController != null &&
      res.updatedTask!.projectId != null) {
    await projectsController.syncTaskSectionLink(
      res.updatedTask!.projectId!,
      res.updatedTask!,
    );
  }
  if (res.generatedNextTask != null &&
      projectsController != null &&
      res.generatedNextTask!.projectId != null) {
    await projectsController.copyTaskSectionLink(
      res.generatedNextTask!.projectId!,
      task.id,
      res.generatedNextTask!,
    );
  }
  if (isMounted != null ? !isMounted() : !context.mounted) return;
  final nextDate =
      res.generatedNextTask?.dueDate ?? res.generatedNextTask?.scheduledDate;
  final message = wasCompleted
      ? 'Reopened "${task.title}"'
      : res.generatedNextTask != null
          ? 'Completed "${task.title}" · Next: ${nextDate?.toIsoString() ?? 'scheduled'}'
          : res.seriesEnded
              ? 'Completed "${task.title}" · Series ended'
              : 'Completed "${task.title}"';

  messenger.clearSnackBars();
  messenger.showSnackBar(
    SnackBar(
      content: Text(message),
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () {
          unawaited(() async {
            if (res.generatedNextTask != null &&
                projectsController != null &&
                res.generatedNextTask!.projectId != null) {
              await projectsController.detachTaskFromProjectSections(
                res.generatedNextTask!.projectId!,
                res.generatedNextTask!.id,
              );
            }
            await tasksController.undoGeneratedRecurrenceCompletion(
              previousTask: previousSnapshot,
              generatedNextTaskId: res.generatedNextTask?.id,
            );
            if (projectsController != null &&
                previousSnapshot.projectId != null) {
              await projectsController.syncTaskSectionLink(
                previousSnapshot.projectId!,
                previousSnapshot,
              );
            }
          }());
        },
      ),
      duration: const Duration(seconds: 4),
    ),
  );
}

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../application/calendar/calendar_controller.dart';
import '../../../application/notes/notes_controller.dart';
import '../../../application/tasks/tasks_controller.dart';
import '../../../core/date/shared_date.dart';
import '../../../core/shared_foundation.dart';
import '../../../core/theme/daywell_theme.dart';
import '../../../domain/calendar/calendar_models.dart';
import '../../../domain/calendar/calendar_reminder_engine.dart';
import '../../../domain/calendar/calendar_view_helpers.dart';
import '../shared_ui_widgets.dart';
import 'calendar_linked_notes.dart';

/// Opens the Add / Edit Calendar Event modal bottom sheet preserving existing
/// validation, progressive disclosure, unsaved-changes guard, reminder notice,
/// delete confirmation, and linked Notes integration.
Future<void> showCalendarEventFormSheet({
  required BuildContext context,
  required CalendarController calendarController,
  NotesController? notesController,
  TasksController? tasksController,
  void Function(String noteId)? onOpenNote,
  CalendarEventEntity? existing,
  CalendarDate? initialDate,
}) async {
  final existingEvent = existing;
  final isEditing = existingEvent != null;
  final titleCtrl = TextEditingController(text: existing?.title ?? '');
  final notesCtrl = TextEditingController(text: existing?.notes ?? '');
  var eventDate = existing?.startDate ??
      initialDate ??
      calendarController.state.selectedCalendarDate;
  CalendarDate? endDate = existing?.endDate;
  var isAllDay = existing?.isAllDay ?? false;
  var startTime = existing?.startTime ?? '10:00';
  var endTime = existing?.endTime ?? '11:00';
  final rawExistingCategory = existing?.category.trim() ?? '';
  final normalizedExistingCategory =
      CalendarViewHelpers.normalizeCategoryKey(rawExistingCategory);
  final matchesStandardCategory = CalendarViewHelpers.standardCategories
      .any((opt) => opt.key == normalizedExistingCategory);
  var category = rawExistingCategory.isEmpty
      ? SharedCalendarContracts.defaultCategory
      : matchesStandardCategory
          ? normalizedExistingCategory
          : rawExistingCategory;
  final formCategoryOptions =
      CalendarViewHelpers.buildFormCategoryOptions(category);
  var hasReminder = existing?.hasReminder ?? true;
  String? titleError;
  String? timeError;
  final initialTitle = titleCtrl.text;
  final initialNotes = notesCtrl.text;
  final initialEventDate = eventDate;
  final initialEndDate = endDate;
  final initialIsAllDay = isAllDay;
  final initialStartTime = startTime;
  final initialEndTime = endTime;
  final initialCategory = category;
  final initialHasReminder = hasReminder;
  final pendingCreateId =
      isEditing ? null : calendarController.generateEventId();
  final scrollCtrl = ScrollController();
  var didCommitOrDelete = false;
  var isSaving = false;
  var isPromptingDiscard = false;
  var lastDirty = false;
  String? saveError;
  String? saveErrorTitle;
  var hasCreateConflict = false;
  var hasDeleteError = false;
  var showMoreDetails =
      isEditing && (endDate != null || notesCtrl.text.trim().isNotEmpty);

  Future<CalendarDate?> pickDate(CalendarDate initial) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: initial.toGregorianUtcMidnight(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (picked == null) return null;
    return CalendarDate.fromDateComponents(picked);
  }

  Future<String?> pickTime(String? initial) async {
    final parsed = initial != null ? DayTimeOfDay.tryParse(initial) : null;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: parsed?.hour ?? 10,
        minute: parsed?.minute ?? 0,
      ),
    );
    if (picked == null) return null;
    final hh = picked.hour.toString().padLeft(2, '0');
    final mm = picked.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  bool hasUnsavedChanges() {
    if (didCommitOrDelete) return false;
    return titleCtrl.text != initialTitle ||
        notesCtrl.text != initialNotes ||
        eventDate != initialEventDate ||
        endDate != initialEndDate ||
        isAllDay != initialIsAllDay ||
        startTime != initialStartTime ||
        endTime != initialEndTime ||
        category != initialCategory ||
        hasReminder != initialHasReminder;
  }

  var scopeAttached = false;
  var controllersDisposed = false;
  void disposeControllers() {
    if (controllersDisposed) return;
    controllersDisposed = true;
    titleCtrl.dispose();
    notesCtrl.dispose();
    scrollCtrl.dispose();
  }

  void scrollToErrorBanner() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!scrollCtrl.hasClients) return;
      unawaited(
        scrollCtrl.animateTo(
          0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        ),
      );
    });
  }

  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    isDismissible: true,
    enableDrag: false,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(SharedDesignTokens.radiusSheet),
      ),
    ),
    builder: (ctx) {
      scopeAttached = true;
      return _CalendarModalDisposeScope(
        onDispose: disposeControllers,
        child: StatefulBuilder(
          builder: (modalContext, setModalState) {
            final semantic = modalContext.daywellColors;
            final dirty = hasUnsavedChanges();
            final selectedCategory =
                formCategoryOptions.any((o) => o.key == category)
                    ? category
                    : SharedCalendarContracts.defaultCategory;
            final calendarState = calendarController.state;
            final showPermissionWarning = hasReminder &&
                calendarState.notificationPermissionStatus ==
                    CalendarNotificationPermissionStatus.denied;

            Future<bool> commitEvent({bool popModal = true}) async {
              if (isSaving || didCommitOrDelete) return false;
              final title = titleCtrl.text.trim();
              if (title.isEmpty) {
                calendarController.clearWriteError();
                saveError = null;
                saveErrorTitle = null;
                hasCreateConflict = false;
                hasDeleteError = false;
                if (ctx.mounted && modalContext.mounted) {
                  setModalState(
                    () => titleError = 'Event title is required',
                  );
                }
                return false;
              }
              if (!isAllDay && (endDate == null || endDate == eventDate)) {
                final startTod = DayTimeOfDay.parse(startTime);
                final endTod = DayTimeOfDay.parse(endTime);
                if (endTod < startTod) {
                  calendarController.clearWriteError();
                  saveError = null;
                  saveErrorTitle = null;
                  hasCreateConflict = false;
                  hasDeleteError = false;
                  if (ctx.mounted && modalContext.mounted) {
                    setModalState(
                      () => timeError = 'End time cannot precede start time',
                    );
                  }
                  return false;
                }
              }
              if (ctx.mounted && modalContext.mounted) {
                setModalState(() {
                  isSaving = true;
                  saveError = null;
                  saveErrorTitle = null;
                  hasCreateConflict = false;
                  hasDeleteError = false;
                });
              } else {
                isSaving = true;
                saveError = null;
                saveErrorTitle = null;
                hasCreateConflict = false;
                hasDeleteError = false;
              }
              final trimmedNotes = notesCtrl.text.trim();
              try {
                bool saved;
                if (existingEvent != null) {
                  final updated = existingEvent.copyWith(
                    title: title,
                    dateIso: eventDate.toIsoString(),
                    endDateIso: endDate?.toIsoString(),
                    clearEndDate: endDate == null,
                    startTime: isAllDay ? null : startTime,
                    endTime: isAllDay ? null : endTime,
                    clearStartTime: isAllDay,
                    clearEndTime: isAllDay,
                    isAllDay: isAllDay,
                    category: category,
                    hasReminder: hasReminder,
                    notes: trimmedNotes.isEmpty ? null : trimmedNotes,
                    clearNotes: trimmedNotes.isEmpty,
                  );
                  saved = await calendarController.updateEvent(updated);
                } else {
                  final created = await calendarController.createEvent(
                    id: pendingCreateId,
                    title: title,
                    dateIso: eventDate.toIsoString(),
                    endDateIso: endDate?.toIsoString(),
                    startTime: isAllDay ? null : startTime,
                    endTime: isAllDay ? null : endTime,
                    isAllDay: isAllDay,
                    category: category,
                    hasReminder: hasReminder,
                    notes: trimmedNotes.isEmpty ? null : trimmedNotes,
                  );
                  saved = created != null;
                  if (saved) {
                    calendarController.setSelectedCalendarDate(eventDate);
                  }
                }
                if (!saved) {
                  final isConflict = !isEditing &&
                      calendarController.lastCreateConflictEvent != null;
                  final message = calendarController.lastWriteErrorMessage ??
                      (isEditing
                          ? 'Could not save changes. Your edits are still here. Please try again.'
                          : 'Could not save this event. Your entered details are still here. Please try again.');
                  final errTitle = isConflict
                      ? 'Earlier version already saved'
                      : (isEditing
                          ? 'Could not save changes'
                          : 'Could not add event');
                  if (ctx.mounted && modalContext.mounted) {
                    setModalState(() {
                      saveError = message;
                      saveErrorTitle = errTitle;
                      hasCreateConflict = isConflict;
                      hasDeleteError = false;
                      isSaving = false;
                    });
                    scrollToErrorBanner();
                  }
                  return false;
                }
                didCommitOrDelete = true;
                if (popModal && ctx.mounted) Navigator.pop(ctx);
                return true;
              } catch (_) {
                final message = isEditing
                    ? 'Could not save changes. Your edits are still here. Please try again.'
                    : 'Could not save this event. Your entered details are still here. Please try again.';
                if (ctx.mounted && modalContext.mounted) {
                  setModalState(() {
                    saveError = message;
                    saveErrorTitle = isEditing
                        ? 'Could not save changes'
                        : 'Could not add event';
                    hasCreateConflict = false;
                    isSaving = false;
                  });
                  scrollToErrorBanner();
                }
                return false;
              } finally {
                if (isSaving && !didCommitOrDelete) {
                  isSaving = false;
                  if (ctx.mounted && modalContext.mounted) {
                    setModalState(() {});
                  }
                }
              }
            }

            Future<bool> confirmNavigateToNote() async {
              if (isSaving || isPromptingDiscard || didCommitOrDelete) {
                return false;
              }
              if (!hasUnsavedChanges()) return true;
              isPromptingDiscard = true;
              try {
                final action = await DaywellUnsavedChangesDialog.show(
                  modalContext,
                  saveLabel: isEditing ? 'Save' : 'Add Event',
                );
                if (!modalContext.mounted || !ctx.mounted) return false;
                switch (action) {
                  case DaywellUnsavedChangesAction.save:
                    return await commitEvent(popModal: false);
                  case DaywellUnsavedChangesAction.discard:
                    didCommitOrDelete = true;
                    return true;
                  case DaywellUnsavedChangesAction.cancel:
                    return false;
                }
              } finally {
                isPromptingDiscard = false;
              }
            }

            Future<void> handleAttemptPop() async {
              if (isSaving || isPromptingDiscard || didCommitOrDelete) return;
              if (!hasUnsavedChanges()) {
                if (ctx.mounted) Navigator.pop(ctx);
                return;
              }
              isPromptingDiscard = true;
              try {
                final action = await DaywellUnsavedChangesDialog.show(
                  modalContext,
                  saveLabel: isEditing ? 'Save' : 'Add Event',
                );
                if (!modalContext.mounted || !ctx.mounted) return;
                switch (action) {
                  case DaywellUnsavedChangesAction.save:
                    await commitEvent();
                    return;
                  case DaywellUnsavedChangesAction.discard:
                    didCommitOrDelete = true;
                    Navigator.pop(ctx);
                    return;
                  case DaywellUnsavedChangesAction.cancel:
                    return;
                }
              } finally {
                isPromptingDiscard = false;
              }
            }

            return PopScope<Object?>(
              canPop: !dirty && !isSaving,
              onPopInvokedWithResult: (bool didPop, Object? _) {
                if (!didPop) {
                  unawaited(handleAttemptPop());
                }
              },
              child: Padding(
                padding: EdgeInsets.only(
                  top: SharedDesignTokens.spacingMd,
                  left: SharedDesignTokens.spacingMd,
                  right: SharedDesignTokens.spacingMd,
                  bottom: MediaQuery.of(modalContext).viewInsets.bottom +
                      SharedDesignTokens.spacingMd,
                ),
                child: SingleChildScrollView(
                  controller: scrollCtrl,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isEditing ? 'Edit Event' : 'Add Event',
                        style: Theme.of(modalContext).textTheme.titleLarge,
                      ),
                      if (saveError != null) ...[
                        const SizedBox(
                          height: SharedDesignTokens.spacingCompact,
                        ),
                        DaywellStatusBanner(
                          tone: DaywellStatusTone.error,
                          liveRegion: true,
                          title: saveErrorTitle ??
                              (isEditing
                                  ? 'Could not save changes'
                                  : 'Could not add event'),
                          message: saveError!,
                          actionLabel: (hasCreateConflict || hasDeleteError)
                              ? null
                              : 'Retry',
                          onActionPressed:
                              (isSaving || hasCreateConflict || hasDeleteError)
                                  ? null
                                  : () => unawaited(commitEvent()),
                        ),
                      ],
                      const SizedBox(
                        height: SharedDesignTokens.spacingCompact,
                      ),
                      DaywellTextField(
                        controller: titleCtrl,
                        autofocus: !isEditing,
                        isRequired: true,
                        label: 'Event Title',
                        hintText: 'e.g. Clinic Appointment',
                        errorText: titleError,
                        onChanged: (_) {
                          final nowDirty = hasUnsavedChanges();
                          if (titleError != null || nowDirty != lastDirty) {
                            lastDirty = nowDirty;
                            setModalState(() => titleError = null);
                          }
                        },
                      ),
                      const SizedBox(
                        height: SharedDesignTokens.spacingCompact,
                      ),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Expanded(
                            child: DaywellButton(
                              label: 'Date: ${eventDate.toIsoString()}',
                              variant: DaywellButtonVariant.outlined,
                              size: DaywellButtonSize.compact,
                              leadingIcon: Icons.calendar_today_outlined,
                              onPressed: () async {
                                final picked = await pickDate(eventDate);
                                if (picked != null &&
                                    ctx.mounted &&
                                    modalContext.mounted) {
                                  setModalState(() {
                                    eventDate = picked;
                                    if (endDate != null &&
                                        endDate!.isBefore(eventDate)) {
                                      endDate = null;
                                    }
                                  });
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: SharedDesignTokens.spacingSm),
                          Expanded(
                            child: DaywellDropdownField<String>(
                              label: 'Category',
                              value: selectedCategory,
                              items: [
                                for (final opt in formCategoryOptions)
                                  DropdownMenuItem(
                                    value: opt.key,
                                    child: Text(opt.label),
                                  ),
                              ],
                              onChanged: (v) {
                                if (v != null) {
                                  setModalState(() => category = v);
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('All Day'),
                        value: isAllDay,
                        onChanged: (val) => setModalState(() {
                          isAllDay = val;
                          timeError = null;
                        }),
                      ),
                      if (!isAllDay) ...[
                        Row(
                          children: [
                            Expanded(
                              child: DaywellButton(
                                label: 'Start: $startTime',
                                variant: DaywellButtonVariant.outlined,
                                size: DaywellButtonSize.compact,
                                leadingIcon: Icons.schedule_outlined,
                                onPressed: () async {
                                  final picked = await pickTime(startTime);
                                  if (picked != null &&
                                      ctx.mounted &&
                                      modalContext.mounted) {
                                    setModalState(() {
                                      startTime = picked;
                                      timeError = null;
                                    });
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: SharedDesignTokens.spacingSm),
                            Expanded(
                              child: DaywellButton(
                                label: 'End: $endTime',
                                variant: DaywellButtonVariant.outlined,
                                size: DaywellButtonSize.compact,
                                leadingIcon: Icons.schedule,
                                onPressed: () async {
                                  final picked = await pickTime(endTime);
                                  if (picked != null &&
                                      ctx.mounted &&
                                      modalContext.mounted) {
                                    setModalState(() {
                                      endTime = picked;
                                      timeError = null;
                                    });
                                  }
                                },
                              ),
                            ),
                          ],
                        ),
                        if (timeError != null) ...[
                          const SizedBox(height: SharedDesignTokens.spacingXs),
                          Text(
                            timeError!,
                            style: Theme.of(modalContext)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: semantic.error),
                          ),
                        ],
                      ],
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Reminder'),
                        subtitle: Text(
                          !hasReminder
                              ? 'No notification scheduled for this event'
                              : isAllDay
                                  ? 'Notifies at 9:00 AM EAT on the start date'
                                  : 'Notifies at $startTime EAT${endDate != null && endDate != eventDate ? ' on the start date' : ''}',
                          style: Theme.of(modalContext)
                              .textTheme
                              .bodySmall
                              ?.copyWith(color: semantic.textSecondary),
                        ),
                        value: hasReminder,
                        onChanged: (val) =>
                            setModalState(() => hasReminder = val),
                      ),
                      if (showPermissionWarning) ...[
                        Padding(
                          padding: const EdgeInsets.only(
                            bottom: SharedDesignTokens.spacingXs,
                          ),
                          child: Text(
                            'Device notification permission is off. Your reminder preference will still be saved.',
                            style: Theme.of(modalContext)
                                .textTheme
                                .bodySmall
                                ?.copyWith(color: semantic.warning),
                          ),
                        ),
                      ],
                      InkWell(
                        borderRadius: BorderRadius.circular(
                          SharedDesignTokens.radiusSm,
                        ),
                        onTap: () => setModalState(
                          () => showMoreDetails = !showMoreDetails,
                        ),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              vertical: SharedDesignTokens.spacingXs,
                            ),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    showMoreDetails
                                        ? 'Fewer details'
                                        : 'More details (Multi-day, Notes)',
                                    style: Theme.of(modalContext)
                                        .textTheme
                                        .labelLarge
                                        ?.copyWith(
                                          color: Theme.of(modalContext)
                                              .colorScheme
                                              .primary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                                ),
                                Icon(
                                  showMoreDetails
                                      ? Icons.expand_less
                                      : Icons.expand_more,
                                  color: Theme.of(modalContext)
                                      .colorScheme
                                      .primary,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (showMoreDetails) ...[
                        const SizedBox(height: SharedDesignTokens.spacingXs),
                        Wrap(
                          spacing: SharedDesignTokens.spacingSm,
                          runSpacing: SharedDesignTokens.spacingSm,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            DaywellButton(
                              label: endDate != null
                                  ? 'End: ${endDate!.toIsoString()}'
                                  : 'Multi-day End',
                              variant: DaywellButtonVariant.outlined,
                              size: DaywellButtonSize.compact,
                              leadingIcon: Icons.event_outlined,
                              onPressed: () async {
                                final picked =
                                    await pickDate(endDate ?? eventDate);
                                if (picked != null &&
                                    !picked.isBefore(eventDate) &&
                                    ctx.mounted &&
                                    modalContext.mounted) {
                                  setModalState(() => endDate = picked);
                                }
                              },
                            ),
                            if (endDate != null)
                              DaywellIconButton(
                                icon: Icons.clear,
                                tooltip: 'Clear end date',
                                onPressed: () =>
                                    setModalState(() => endDate = null),
                              ),
                          ],
                        ),
                        const SizedBox(
                          height: SharedDesignTokens.spacingCompact,
                        ),
                        DaywellTextField(
                          controller: notesCtrl,
                          label: 'Notes (optional)',
                          hintText: 'Add notes or details...',
                          maxLines: 2,
                          onChanged: (_) {
                            final nowDirty = hasUnsavedChanges();
                            if (nowDirty != lastDirty) {
                              lastDirty = nowDirty;
                              setModalState(() {});
                            }
                          },
                        ),
                      ],
                      if (existingEvent != null && notesController != null) ...[
                        const SizedBox(height: SharedDesignTokens.spacingSm),
                        CalendarEventLinkedNotesSection(
                          hostContext: context,
                          sheetNavigatorContext: ctx,
                          event: existingEvent,
                          calendarController: calendarController,
                          notesController: notesController,
                          tasksController: tasksController,
                          onOpenNote: onOpenNote,
                          onConfirmBeforeNavigate: confirmNavigateToNote,
                        ),
                      ],
                      const SizedBox(height: SharedDesignTokens.spacingMd),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          if (existingEvent != null)
                            DaywellButton(
                              label: 'Delete',
                              variant: DaywellButtonVariant.destructive,
                              size: DaywellButtonSize.compact,
                              leadingIcon: Icons.delete_outline,
                              onPressed: isSaving
                                  ? null
                                  : () async {
                                      final confirmed =
                                          await DaywellConfirmationDialog.show(
                                        modalContext,
                                        title: 'Delete event?',
                                        message:
                                            'Delete "${existingEvent.title}" from Calendar?',
                                        confirmLabel: 'Delete',
                                        isDestructive: true,
                                        icon: Icons.delete_outline,
                                      );
                                      if (!confirmed ||
                                          isSaving ||
                                          didCommitOrDelete ||
                                          !ctx.mounted ||
                                          !modalContext.mounted) {
                                        return;
                                      }
                                      setModalState(() {
                                        isSaving = true;
                                        saveError = null;
                                        saveErrorTitle = null;
                                        hasCreateConflict = false;
                                        hasDeleteError = false;
                                      });
                                      try {
                                        final deleted = await calendarController
                                            .deleteEvent(existingEvent.id);
                                        if (!deleted) {
                                          if (ctx.mounted &&
                                              modalContext.mounted) {
                                            setModalState(() {
                                              saveError = calendarController
                                                      .lastWriteErrorMessage ??
                                                  'Could not delete this event. Please try again.';
                                              saveErrorTitle =
                                                  'Could not delete event';
                                              hasCreateConflict = false;
                                              hasDeleteError = true;
                                              isSaving = false;
                                            });
                                            scrollToErrorBanner();
                                          }
                                          return;
                                        }
                                        didCommitOrDelete = true;
                                        if (ctx.mounted) Navigator.pop(ctx);
                                      } catch (_) {
                                        if (ctx.mounted &&
                                            modalContext.mounted) {
                                          setModalState(() {
                                            saveError =
                                                'Could not delete this event. Please try again.';
                                            saveErrorTitle =
                                                'Could not delete event';
                                            hasCreateConflict = false;
                                            hasDeleteError = true;
                                            isSaving = false;
                                          });
                                          scrollToErrorBanner();
                                        }
                                      } finally {
                                        if (isSaving && !didCommitOrDelete) {
                                          isSaving = false;
                                          if (ctx.mounted &&
                                              modalContext.mounted) {
                                            setModalState(() {});
                                          }
                                        }
                                      }
                                    },
                            )
                          else
                            const SizedBox.shrink(),
                          Row(
                            children: [
                              DaywellButton(
                                label: 'Cancel',
                                variant: DaywellButtonVariant.text,
                                size: DaywellButtonSize.compact,
                                onPressed: isSaving
                                    ? null
                                    : () => unawaited(
                                          Navigator.of(ctx).maybePop(),
                                        ),
                              ),
                              const SizedBox(
                                width: SharedDesignTokens.spacingSm,
                              ),
                              DaywellButton(
                                label: isEditing ? 'Save' : 'Add Event',
                                variant: DaywellButtonVariant.primary,
                                size: DaywellButtonSize.compact,
                                isLoading: isSaving,
                                onPressed: isSaving
                                    ? null
                                    : () => unawaited(commitEvent()),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      );
    },
  );
  if (!scopeAttached) {
    disposeControllers();
  }
}

class _CalendarModalDisposeScope extends StatefulWidget {
  final VoidCallback onDispose;
  final Widget child;

  const _CalendarModalDisposeScope({
    required this.onDispose,
    required this.child,
  });

  @override
  State<_CalendarModalDisposeScope> createState() =>
      _CalendarModalDisposeScopeState();
}

class _CalendarModalDisposeScopeState
    extends State<_CalendarModalDisposeScope> {
  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

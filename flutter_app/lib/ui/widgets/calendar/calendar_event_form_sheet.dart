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
import 'calendar_dual_date_picker.dart';
import 'calendar_linked_notes.dart';

/// Opens the Add / Edit Calendar Event modal bottom sheet organized into
/// grouped sections (Event details, Date and time, Additional details,
/// Reminder) while preserving validation, safe writes, unsaved-changes guard,
/// reminder notice, delete confirmation, and linked Notes integration.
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
  final locationCtrl = TextEditingController(text: existing?.location ?? '');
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
  var recurrence =
      CalendarEventRecurrence.normalize(existing?.recurrence) ?? 'none';
  var hasReminder = existing?.hasReminder ?? false;
  String? titleError;
  String? timeError;
  final initialTitle = titleCtrl.text;
  final initialNotes = notesCtrl.text;
  final initialLocation = locationCtrl.text;
  final initialEventDate = eventDate;
  final initialEndDate = endDate;
  final initialIsAllDay = isAllDay;
  final initialStartTime = startTime;
  final initialEndTime = endTime;
  final initialCategory = category;
  final initialRecurrence = recurrence;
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

  Future<CalendarDate?> pickDate(
    CalendarDate initial, {
    CalendarDate? firstDate,
    CalendarDate? lastDate,
    String? title,
  }) async {
    return showCalendarDualDatePicker(
      context: context,
      initialDate: initial,
      primarySystem: calendarController.state.primaryCalendarSystem,
      firstDate: firstDate ?? CalendarDate(year: 2000, month: 1, day: 1),
      lastDate: lastDate ?? CalendarDate(year: 2100, month: 12, day: 31),
      title: title,
    );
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
        locationCtrl.text != initialLocation ||
        eventDate != initialEventDate ||
        endDate != initialEndDate ||
        isAllDay != initialIsAllDay ||
        startTime != initialStartTime ||
        endTime != initialEndTime ||
        category != initialCategory ||
        recurrence != initialRecurrence ||
        hasReminder != initialHasReminder;
  }

  var scopeAttached = false;
  var controllersDisposed = false;
  void disposeControllers() {
    if (controllersDisposed) return;
    controllersDisposed = true;
    titleCtrl.dispose();
    notesCtrl.dispose();
    locationCtrl.dispose();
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
            final selectedRecurrence =
                _eventRecurrenceOptions.any((o) => o.key == recurrence)
                    ? recurrence
                    : 'none';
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
              final trimmedLocation = locationCtrl.text.trim();
              final normalizedRecurrence =
                  CalendarEventRecurrence.normalize(recurrence);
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
                    location: trimmedLocation.isEmpty ? null : trimmedLocation,
                    clearLocation: trimmedLocation.isEmpty,
                    recurrence: normalizedRecurrence,
                    clearRecurrence: normalizedRecurrence == null,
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
                    location: trimmedLocation.isEmpty ? null : trimmedLocation,
                    recurrence: normalizedRecurrence,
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
                      const _EventFormSectionHeader(title: 'Event details'),
                      const SizedBox(height: SharedDesignTokens.spacingSm),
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
                      DaywellDropdownField<String>(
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
                            setModalState(() {
                              category = v;
                              lastDirty = hasUnsavedChanges();
                            });
                          }
                        },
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
                      Divider(
                        height: SharedDesignTokens.spacingLg,
                        color: semantic.divider,
                      ),
                      const _EventFormSectionHeader(title: 'Date and time'),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('All Day'),
                        value: isAllDay,
                        onChanged: (val) => setModalState(() {
                          isAllDay = val;
                          timeError = null;
                          lastDirty = hasUnsavedChanges();
                        }),
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingXs),
                      LayoutBuilder(
                        builder: (layoutCtx, constraints) {
                          final textScale = MediaQuery.textScalerOf(layoutCtx)
                              .scale(1.0);
                          final stackDates = constraints.maxWidth < 400 ||
                              textScale >= 1.3;
                          final startDateButton = DaywellButton(
                            label: 'Date: ${eventDate.toIsoString()}',
                            variant: DaywellButtonVariant.outlined,
                            size: DaywellButtonSize.compact,
                            leadingIcon: Icons.calendar_today_outlined,
                            onPressed: () async {
                              final picked = await pickDate(
                                eventDate,
                                title: 'Select start date',
                              );
                              if (picked != null &&
                                  ctx.mounted &&
                                  modalContext.mounted) {
                                setModalState(() {
                                  eventDate = picked;
                                  if (endDate != null &&
                                      endDate!.isBefore(eventDate)) {
                                    endDate = null;
                                  }
                                  lastDirty = hasUnsavedChanges();
                                });
                              }
                            },
                          );
                          final endDateControls = Row(
                            mainAxisSize: stackDates
                                ? MainAxisSize.max
                                : MainAxisSize.min,
                            children: [
                              Flexible(
                                fit: stackDates ? FlexFit.tight : FlexFit.loose,
                                child: DaywellButton(
                                  label: endDate != null
                                      ? 'End: ${endDate!.toIsoString()}'
                                      : 'Multi-day End',
                                  variant: DaywellButtonVariant.outlined,
                                  size: DaywellButtonSize.compact,
                                  leadingIcon: Icons.event_outlined,
                                  onPressed: () async {
                                    final picked = await pickDate(
                                      endDate ?? eventDate,
                                      firstDate: eventDate,
                                      title: 'Select end date',
                                    );
                                    if (picked != null &&
                                        !picked.isBefore(eventDate) &&
                                        ctx.mounted &&
                                        modalContext.mounted) {
                                      setModalState(() {
                                        endDate = picked;
                                        lastDirty = hasUnsavedChanges();
                                      });
                                    }
                                  },
                                ),
                              ),
                              if (endDate != null) ...[
                                const SizedBox(
                                  width: SharedDesignTokens.spacingXs,
                                ),
                                DaywellIconButton(
                                  icon: Icons.clear,
                                  tooltip: 'Clear end date',
                                  onPressed: () => setModalState(() {
                                    endDate = null;
                                    lastDirty = hasUnsavedChanges();
                                  }),
                                ),
                              ],
                            ],
                          );
                          if (stackDates) {
                            return Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                startDateButton,
                                const SizedBox(
                                  height: SharedDesignTokens.spacingSm,
                                ),
                                endDateControls,
                              ],
                            );
                          }
                          return Row(
                            children: [
                              Expanded(child: startDateButton),
                              const SizedBox(
                                width: SharedDesignTokens.spacingSm,
                              ),
                              Expanded(child: endDateControls),
                            ],
                          );
                        },
                      ),
                      if (!isAllDay) ...[
                        const SizedBox(height: SharedDesignTokens.spacingSm),
                        LayoutBuilder(
                          builder: (layoutCtx, constraints) {
                            final textScale = MediaQuery.textScalerOf(layoutCtx)
                                .scale(1.0);
                            final stackTimes = constraints.maxWidth < 300 ||
                                (constraints.maxWidth < 360 &&
                                    textScale >= 1.3);
                            final startTimeButton = DaywellButton(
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
                                    lastDirty = hasUnsavedChanges();
                                  });
                                }
                              },
                            );
                            final endTimeButton = DaywellButton(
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
                                    lastDirty = hasUnsavedChanges();
                                  });
                                }
                              },
                            );
                            if (stackTimes) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  startTimeButton,
                                  const SizedBox(
                                    height: SharedDesignTokens.spacingSm,
                                  ),
                                  endTimeButton,
                                ],
                              );
                            }
                            return Row(
                              children: [
                                Expanded(child: startTimeButton),
                                const SizedBox(
                                  width: SharedDesignTokens.spacingSm,
                                ),
                                Expanded(child: endTimeButton),
                              ],
                            );
                          },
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
                      Divider(
                        height: SharedDesignTokens.spacingLg,
                        color: semantic.divider,
                      ),
                      const _EventFormSectionHeader(
                        title: 'Additional details',
                      ),
                      const SizedBox(height: SharedDesignTokens.spacingSm),
                      DaywellTextField(
                        controller: locationCtrl,
                        label: 'Location (optional)',
                        hintText: 'Add a location...',
                        prefixIcon: const Icon(Icons.location_on_outlined),
                        onChanged: (_) {
                          final nowDirty = hasUnsavedChanges();
                          if (nowDirty != lastDirty) {
                            lastDirty = nowDirty;
                            setModalState(() {});
                          }
                        },
                      ),
                      const SizedBox(
                        height: SharedDesignTokens.spacingCompact,
                      ),
                      DaywellDropdownField<String>(
                        label: 'Recurrence',
                        value: selectedRecurrence,
                        prefixIcon: const Icon(Icons.repeat_outlined),
                        items: [
                          for (final opt in _eventRecurrenceOptions)
                            DropdownMenuItem(
                              value: opt.key,
                              child: Text(opt.label),
                            ),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setModalState(() {
                              recurrence = v;
                              lastDirty = hasUnsavedChanges();
                            });
                          }
                        },
                      ),
                      Divider(
                        height: SharedDesignTokens.spacingLg,
                        color: semantic.divider,
                      ),
                      const _EventFormSectionHeader(title: 'Reminder'),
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
                        onChanged: (val) => setModalState(() {
                          hasReminder = val;
                          lastDirty = hasUnsavedChanges();
                        }),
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
                      SizedBox(
                        width: double.infinity,
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: SharedDesignTokens.spacingSm,
                          runSpacing: SharedDesignTokens.spacingSm,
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
                                            await DaywellConfirmationDialog
                                                .show(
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
                                          final deleted =
                                              await calendarController
                                                  .deleteEvent(
                                            existingEvent.id,
                                          );
                                          if (!deleted) {
                                            if (ctx.mounted &&
                                                modalContext.mounted) {
                                              final msg = calendarController
                                                  .lastWriteErrorMessage;
                                              setModalState(() {
                                                saveError = msg ??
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
                            Wrap(
                              spacing: SharedDesignTokens.spacingSm,
                              runSpacing: SharedDesignTokens.spacingSm,
                              crossAxisAlignment: WrapCrossAlignment.center,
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

class _EventRecurrenceOption {
  final String key;
  final String label;

  const _EventRecurrenceOption(this.key, this.label);
}

const List<_EventRecurrenceOption> _eventRecurrenceOptions = [
  _EventRecurrenceOption('none', 'None'),
  _EventRecurrenceOption('daily', 'Daily'),
  _EventRecurrenceOption('weekly', 'Weekly'),
  _EventRecurrenceOption('monthly', 'Monthly'),
  _EventRecurrenceOption('yearly', 'Yearly'),
];

class _EventFormSectionHeader extends StatelessWidget {
  final String title;

  const _EventFormSectionHeader({required this.title});

  @override
  Widget build(BuildContext context) {
    final semantic = context.daywellColors;
    return Semantics(
      header: true,
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: semantic.textSecondary,
              fontWeight: FontWeight.w600,
            ),
      ),
    );
  }
}

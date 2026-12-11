import 'package:flutter/material.dart';

import '../../../core/shared_foundation.dart';
import '../patterns/daywell_workspace_nav_primitives.dart';

/// Shared layout constants and widget keys for [NotesWorkspaceNavPanel] and its
/// extracted child widgets.
abstract final class NotesWorkspaceNavKeys {
  static const double minRowHeight = DaywellWorkspaceNavRow.minRowHeight;
  static const double leafSpacerWidth = SharedDesignTokens.spacingLg;
  static const double depthIndentStep = 12.0;
  static const double maxDepthIndent = 48.0;

  static const Key panelKey = ValueKey<String>('notes_nav_panel');
  static const Key allNotesKey = ValueKey<String>('notes_nav_all');
  static const Key favoritesKey = ValueKey<String>('notes_nav_favorites');
  static const Key recentKey = ValueKey<String>('notes_nav_recent');
  static const Key archiveSectionKey =
      ValueKey<String>('notes_nav_archive_trash_section');
  static const Key archiveKey = ValueKey<String>('notes_nav_archive');
  static const Key trashKey = ValueKey<String>('notes_nav_trash');
  static const Key closeButtonKey = ValueKey<String>('notes_nav_close_btn');
  static const Key newFolderButtonKey =
      ValueKey<String>('notes_nav_new_folder_btn');
  static const Key pinnedFoldersSectionKey =
      ValueKey<String>('notes_nav_pinned_folders_section');
  static const Key pinnedFolderActionsSheetKey =
      ValueKey<String>('notes_nav_pinned_actions_sheet');
  static const Key folderActionsSheetKey =
      ValueKey<String>('notes_nav_folder_actions_sheet');
  static const Key folderActionNewNoteKey =
      ValueKey<String>('notes_nav_action_new_note');
  static const Key folderActionNewSubfolderKey =
      ValueKey<String>('notes_nav_action_new_subfolder');
  static const Key folderActionRenameKey =
      ValueKey<String>('notes_nav_action_rename');
  static const Key folderActionMoveKey =
      ValueKey<String>('notes_nav_action_move');
  static const Key folderActionDeleteKey =
      ValueKey<String>('notes_nav_action_delete');
  static const Key folderDialogKey =
      ValueKey<String>('notes_nav_folder_dialog');
  static const Key folderDialogInputKey =
      ValueKey<String>('notes_nav_folder_dialog_input');
  static const Key folderDialogSubmitKey =
      ValueKey<String>('notes_nav_folder_dialog_submit');
  static const Key folderDialogCancelKey =
      ValueKey<String>('notes_nav_folder_dialog_cancel');
  static const Key folderRenameDialogKey =
      ValueKey<String>('notes_nav_folder_rename_dialog');
  static const Key folderRenameDialogInputKey =
      ValueKey<String>('notes_nav_folder_rename_input');
  static const Key folderRenameDialogSubmitKey =
      ValueKey<String>('notes_nav_folder_rename_submit');
  static const Key folderRenameDialogCancelKey =
      ValueKey<String>('notes_nav_folder_rename_cancel');
  static const Key folderMoveDialogKey =
      ValueKey<String>('notes_nav_folder_move_dialog');
  static const Key folderMoveRootOptionKey =
      ValueKey<String>('notes_nav_folder_move_root');
  static const Key folderMoveDialogSubmitKey =
      ValueKey<String>('notes_nav_folder_move_submit');
  static const Key folderMoveDialogCancelKey =
      ValueKey<String>('notes_nav_folder_move_cancel');
  static const Key folderDeleteBlockedDialogKey =
      ValueKey<String>('notes_nav_folder_delete_blocked_dialog');
  static const Key folderDeleteBlockedSheetKey =
      ValueKey<String>('notes_nav_folder_delete_blocked_sheet');
  static const Key folderDeleteBlockedMoveChildKey =
      ValueKey<String>('notes_nav_folder_delete_blocked_move_child');
  static const Key folderDeleteBlockedBackKey =
      ValueKey<String>('notes_nav_folder_delete_blocked_back');
  static const Key folderDeleteDialogKey =
      ValueKey<String>('notes_nav_folder_delete_dialog');
  static const Key folderDeleteSheetKey =
      ValueKey<String>('notes_nav_folder_delete_sheet');
  static const Key folderDeleteConfirmKey =
      ValueKey<String>('notes_nav_folder_delete_confirm');
  static const Key folderDeleteCancelKey =
      ValueKey<String>('notes_nav_folder_delete_cancel');

  static Key pinnedFolderItemKey(String folderId) =>
      ValueKey<String>('notes_nav_pinned_folder_$folderId');

  static Key pinnedFolderActionsKey(String folderId) =>
      ValueKey<String>('notes_nav_pinned_actions_$folderId');

  static Key pinnedFolderActionUnpinKey(String folderId) =>
      ValueKey<String>('notes_nav_pinned_action_unpin_$folderId');

  static Key folderActionPinKey(String folderId) =>
      ValueKey<String>('notes_nav_action_pin_$folderId');

  static Key folderPinnedIndicatorKey(String folderId) =>
      ValueKey<String>('notes_nav_folder_pinned_$folderId');

  static Key folderItemKey(String folderId) =>
      ValueKey<String>('notes_nav_folder_$folderId');

  static Key folderToggleKey(String folderId) =>
      ValueKey<String>('notes_nav_folder_toggle_$folderId');

  static Key folderLeafSpacerKey(String folderId) =>
      ValueKey<String>('notes_nav_folder_spacer_$folderId');

  static Key folderActionsKey(String folderId) =>
      ValueKey<String>('notes_nav_folder_actions_$folderId');

  static Key folderMoveOptionKey(String folderId) =>
      ValueKey<String>('notes_nav_folder_move_opt_$folderId');

  static Key folderDeleteOptionKey(String folderId) =>
      ValueKey<String>('notes_nav_folder_delete_opt_$folderId');
}

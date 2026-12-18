import 'package:flutter/material.dart';

/// Semantic icon registry for Daywell UI (ADR-021 Stage 1.5).
///
/// Screens and shared components adopt [DaywellIcons] rather than binding
/// directly to package-specific icon sets. Under ADR-021 ("No SF Symbols",
/// dependency freeze), Daywell uses Flutter's bundled Material icon family
/// (`uses-material-design: true`), favoring clean outlined and rounded glyphs.
class DaywellIcons {
  const DaywellIcons._();

  // ---------------------------------------------------------------------------
  // Shell & Primary Navigation
  // ---------------------------------------------------------------------------

  static const IconData navToday = Icons.home_outlined;
  static const IconData navTodaySelected = Icons.home_rounded;
  static const IconData navTasks = Icons.check_circle_outline_rounded;
  static const IconData navTasksSelected = Icons.check_circle_rounded;
  static const IconData navCalendar = Icons.calendar_today_outlined;
  static const IconData navCalendarSelected = Icons.calendar_today_rounded;
  static const IconData navNotes = Icons.menu_book_outlined;
  static const IconData navNotesSelected = Icons.menu_book_rounded;
  static const IconData navFinance = Icons.account_balance_wallet_outlined;
  static const IconData navFinanceSelected =
      Icons.account_balance_wallet_rounded;
  static const IconData navProjects = Icons.layers_outlined;
  static const IconData navProjectsSelected = Icons.layers_rounded;
  static const IconData navMore = Icons.tune_outlined;
  static const IconData navMoreSelected = Icons.tune_rounded;

  static const IconData home = navToday;
  static const IconData homeSelected = navTodaySelected;
  static const IconData projects = navProjects;
  static const IconData quickCapture = Icons.flash_on_rounded;
  static const IconData refresh = Icons.refresh;
  static const IconData restoreBackup = Icons.restore_page_outlined;
  static const IconData exportBackup = Icons.save_alt;
  static const IconData menu = Icons.menu_rounded;
  static const IconData menuOpen = Icons.menu_open_rounded;

  // ---------------------------------------------------------------------------
  // Core Actions & Navigation Controls
  // ---------------------------------------------------------------------------

  static const IconData add = Icons.add;
  static const IconData addCircle = Icons.add_circle_outline;
  static const IconData remove = Icons.remove;
  static const IconData removeCircle = Icons.remove_circle_outline;
  static const IconData delete = Icons.delete_outline;
  static const IconData edit = Icons.edit_outlined;
  static const IconData editNote = Icons.edit_note_outlined;
  static const IconData search = Icons.search;
  static const IconData filter = Icons.filter_list;
  static const IconData clear = Icons.clear;
  static const IconData close = Icons.close;
  static const IconData closeRounded = Icons.close_rounded;
  static const IconData back = Icons.arrow_back;
  static const IconData forward = Icons.arrow_forward;
  static const IconData chevronLeft = Icons.chevron_left;
  static const IconData chevronRight = Icons.chevron_right;
  static const IconData arrowUp = Icons.arrow_upward;
  static const IconData arrowDown = Icons.arrow_downward;
  static const IconData expandLess = Icons.expand_less;
  static const IconData expandMore = Icons.expand_more;
  static const IconData moreActions = Icons.more_horiz_rounded;
  static const IconData settings = Icons.settings_outlined;
  static const IconData tune = Icons.tune;

  // ---------------------------------------------------------------------------
  // Selection, Status & Semantic Feedback
  // ---------------------------------------------------------------------------

  static const IconData check = Icons.check;
  static const IconData checkCircle = Icons.check_circle;
  static const IconData checkCircleOutline = Icons.check_circle_outline;
  static const IconData radioChecked = Icons.radio_button_checked;
  static const IconData radioUnchecked = Icons.radio_button_unchecked;
  static const IconData info = Icons.info_outline;
  static const IconData infoRounded = Icons.info_outline_rounded;
  static const IconData warning = Icons.warning_amber_rounded;
  static const IconData error = Icons.error_outline;
  static const IconData verified = Icons.verified_outlined;
  static const IconData shield = Icons.shield_outlined;
  static const IconData lock = Icons.lock_outline;
  static const IconData voided = Icons.block;

  // ---------------------------------------------------------------------------
  // Workspace, Calendar, Daily Rhythm & General Productivity
  // ---------------------------------------------------------------------------

  static const IconData calendar = navCalendar;
  static const IconData calendarSelected = navCalendarSelected;
  static const IconData calendarMonth = Icons.calendar_month_outlined;
  static const IconData time = Icons.schedule_outlined;
  static const IconData scheduleEvent = Icons.event_outlined;
  static const IconData eventNote = Icons.event_note_outlined;
  static const IconData eventAvailable = Icons.event_available_outlined;
  static const IconData inbox = Icons.inbox_outlined;
  static const IconData archive = Icons.archive_outlined;
  static const IconData unarchive = Icons.unarchive_outlined;
  static const IconData restore = Icons.restore;
  static const IconData undo = Icons.undo_outlined;
  static const IconData history = Icons.history_outlined;
  static const IconData taskReview = Icons.fact_check_outlined;
  static const IconData noteEdit = Icons.note_alt_outlined;
  static const IconData bookmark = Icons.bookmark_border;
  static const IconData label = Icons.label_outline;
  static const IconData streak = Icons.local_fire_department_outlined;
  static const IconData freeze = Icons.ac_unit;
  static const IconData faithBook = navNotes;
  static const IconData faithSupport = Icons.volunteer_activism_outlined;
  static const IconData palette = Icons.palette_outlined;
  static const IconData paletteSelected = Icons.palette_rounded;
  static const IconData typography = Icons.text_fields_outlined;
  static const IconData typographySelected = Icons.text_fields_rounded;
  static const IconData dashboard = Icons.dashboard_outlined;
  static const IconData notifications = Icons.notifications_none;

  // ---------------------------------------------------------------------------
  // Finance Domain & Portability
  // ---------------------------------------------------------------------------

  static const IconData wallet = navFinance;
  static const IconData walletSelected = navFinanceSelected;
  static const IconData bank = Icons.account_balance_outlined;
  static const IconData card = Icons.credit_card_outlined;
  static const IconData savings = Icons.savings_outlined;
  static const IconData payments = Icons.payments_outlined;
  static const IconData transfer = Icons.swap_horiz;
  static const IconData sortOrder = Icons.swap_vert;
  static const IconData split = Icons.call_split;
  static const IconData incomeArrow = Icons.call_received_outlined;
  static const IconData expenseArrow = Icons.call_made_outlined;
  static const IconData repeat = Icons.repeat_outlined;
  static const IconData receipt = Icons.receipt_long_outlined;
  static const IconData sms = Icons.sms_outlined;
  static const IconData smsApproved = Icons.mark_email_read_outlined;
  static const IconData analytics = Icons.analytics_outlined;
  static const IconData pieChart = Icons.pie_chart_outline;
  static const IconData category = Icons.category_outlined;
  static const IconData balanceScale = Icons.balance_outlined;
  static const IconData people = Icons.people_outline;
  static const IconData personAdd = Icons.person_add_outlined;
  static const IconData personSearch = Icons.person_search_outlined;
  static const IconData handshake = Icons.handshake_outlined;
  static const IconData share = Icons.share_outlined;
  static const IconData download = Icons.download_outlined;
  static const IconData upload = Icons.upload_outlined;
  static const IconData copy = Icons.copy;
  static const IconData paste = Icons.content_paste_outlined;
  static const IconData link = Icons.link;
  static const IconData sync = Icons.sync;
  static const IconData reset = Icons.restart_alt;
  static const IconData smartphone = Icons.smartphone_outlined;
  static const IconData play = Icons.play_arrow_outlined;
  static const IconData accountTree = Icons.account_tree_outlined;

  /// Unmodifiable semantic registry used by governance and verification tests.
  static const Map<String, IconData> semanticRegistry = <String, IconData>{
    'navToday': navToday,
    'navTodaySelected': navTodaySelected,
    'navTasks': navTasks,
    'navTasksSelected': navTasksSelected,
    'navCalendar': navCalendar,
    'navCalendarSelected': navCalendarSelected,
    'navNotes': navNotes,
    'navNotesSelected': navNotesSelected,
    'navFinance': navFinance,
    'navFinanceSelected': navFinanceSelected,
    'navProjects': navProjects,
    'navProjectsSelected': navProjectsSelected,
    'navMore': navMore,
    'navMoreSelected': navMoreSelected,
    'home': home,
    'homeSelected': homeSelected,
    'projects': projects,
    'quickCapture': quickCapture,
    'refresh': refresh,
    'restoreBackup': restoreBackup,
    'exportBackup': exportBackup,
    'menu': menu,
    'menuOpen': menuOpen,
    'add': add,
    'addCircle': addCircle,
    'remove': remove,
    'removeCircle': removeCircle,
    'delete': delete,
    'edit': edit,
    'editNote': editNote,
    'search': search,
    'filter': filter,
    'clear': clear,
    'close': close,
    'closeRounded': closeRounded,
    'back': back,
    'forward': forward,
    'chevronLeft': chevronLeft,
    'chevronRight': chevronRight,
    'arrowUp': arrowUp,
    'arrowDown': arrowDown,
    'expandLess': expandLess,
    'expandMore': expandMore,
    'moreActions': moreActions,
    'settings': settings,
    'tune': tune,
    'check': check,
    'checkCircle': checkCircle,
    'checkCircleOutline': checkCircleOutline,
    'radioChecked': radioChecked,
    'radioUnchecked': radioUnchecked,
    'info': info,
    'infoRounded': infoRounded,
    'warning': warning,
    'error': error,
    'verified': verified,
    'shield': shield,
    'lock': lock,
    'voided': voided,
    'calendar': calendar,
    'calendarSelected': calendarSelected,
    'calendarMonth': calendarMonth,
    'time': time,
    'scheduleEvent': scheduleEvent,
    'eventNote': eventNote,
    'eventAvailable': eventAvailable,
    'inbox': inbox,
    'archive': archive,
    'unarchive': unarchive,
    'restore': restore,
    'undo': undo,
    'history': history,
    'taskReview': taskReview,
    'noteEdit': noteEdit,
    'bookmark': bookmark,
    'label': label,
    'streak': streak,
    'freeze': freeze,
    'faithBook': faithBook,
    'faithSupport': faithSupport,
    'palette': palette,
    'paletteSelected': paletteSelected,
    'typography': typography,
    'typographySelected': typographySelected,
    'dashboard': dashboard,
    'notifications': notifications,
    'wallet': wallet,
    'walletSelected': walletSelected,
    'bank': bank,
    'card': card,
    'savings': savings,
    'payments': payments,
    'transfer': transfer,
    'sortOrder': sortOrder,
    'split': split,
    'incomeArrow': incomeArrow,
    'expenseArrow': expenseArrow,
    'repeat': repeat,
    'receipt': receipt,
    'sms': sms,
    'smsApproved': smsApproved,
    'analytics': analytics,
    'pieChart': pieChart,
    'category': category,
    'balanceScale': balanceScale,
    'people': people,
    'personAdd': personAdd,
    'personSearch': personSearch,
    'handshake': handshake,
    'share': share,
    'download': download,
    'upload': upload,
    'copy': copy,
    'paste': paste,
    'link': link,
    'sync': sync,
    'reset': reset,
    'smartphone': smartphone,
    'play': play,
    'accountTree': accountTree,
  };
}

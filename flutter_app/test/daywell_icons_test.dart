import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/ui/shell/daywell_shell_routes.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

void main() {
  group('Stage 1.5 — DaywellIcons Semantic Registry & Coverage', () {
    test('every registered icon uses MaterialIcons with a valid codePoint', () {
      expect(DaywellIcons.semanticRegistry, isNotEmpty);

      for (final entry in DaywellIcons.semanticRegistry.entries) {
        final icon = entry.value;
        expect(
          icon.codePoint,
          greaterThan(0),
          reason: '${entry.key} must have a non-zero codePoint',
        );
        expect(
          icon.fontFamily,
          equals('MaterialIcons'),
          reason: '${entry.key} must resolve to MaterialIcons under ADR-021',
        );
        expect(
          icon.fontPackage,
          isNull,
          reason: '${entry.key} must not rely on external font packages',
        );
      }
    });

    test('covers every primary and secondary shell route icon', () {
      final registeredIcons = DaywellIcons.semanticRegistry.values.toSet();

      for (final dest in kDaywellPrimaryDestinations) {
        expect(
          registeredIcons,
          contains(dest.icon),
          reason: 'Missing primary shell icon for ${dest.routeKey}',
        );
        expect(
          registeredIcons,
          contains(dest.selectedIcon),
          reason: 'Missing selected shell icon for ${dest.routeKey}',
        );
      }

      for (final dest in kDaywellSecondaryDestinations) {
        expect(
          registeredIcons,
          contains(dest.icon),
          reason: 'Missing secondary shell icon for ${dest.routeKey}',
        );
        expect(
          registeredIcons,
          contains(dest.selectedIcon),
          reason: 'Missing selected secondary icon for ${dest.routeKey}',
        );
      }

      const shellUtilityIcons = <IconData>[
        Icons.flash_on_rounded,
        Icons.calendar_month_outlined,
        Icons.refresh,
        Icons.restore_page_outlined,
        Icons.save_alt,
      ];
      for (final icon in shellUtilityIcons) {
        expect(registeredIcons, contains(icon));
      }
    });

    test('covers every icon used across core and Finance shared widgets', () {
      final registeredIcons = DaywellIcons.semanticRegistry.values.toSet();

      const coreSharedWidgetIcons = <IconData>[
        Icons.ac_unit,
        Icons.account_balance_wallet_outlined,
        Icons.add,
        Icons.archive_outlined,
        Icons.arrow_forward,
        Icons.bookmark_border,
        Icons.calendar_month_outlined,
        Icons.check,
        Icons.check_circle,
        Icons.check_circle_outline,
        Icons.clear,
        Icons.close,
        Icons.delete_outline,
        Icons.error_outline,
        Icons.event_available_outlined,
        Icons.expand_less,
        Icons.expand_more,
        Icons.fact_check_outlined,
        Icons.filter_list,
        Icons.flash_on_rounded,
        Icons.home_outlined,
        Icons.home_rounded,
        Icons.inbox_outlined,
        Icons.info_outline,
        Icons.label_outline,
        Icons.local_fire_department_outlined,
        Icons.lock_outline,
        Icons.menu_book_outlined,
        Icons.note_alt_outlined,
        Icons.palette_outlined,
        Icons.palette_rounded,
        Icons.radio_button_unchecked,
        Icons.search,
        Icons.shield_outlined,
        Icons.text_fields_outlined,
        Icons.text_fields_rounded,
        Icons.tune,
        Icons.verified_outlined,
        Icons.volunteer_activism_outlined,
        Icons.warning_amber_rounded,
      ];

      const financeSharedWidgetIcons = <IconData>[
        Icons.add_circle_outline,
        Icons.archive_outlined,
        Icons.arrow_back,
        Icons.block,
        Icons.chevron_right,
        Icons.close,
        Icons.close_rounded,
        Icons.edit_note_outlined,
        Icons.edit_outlined,
        Icons.expand_less,
        Icons.expand_more,
        Icons.handshake_outlined,
        Icons.history_outlined,
        Icons.info_outline_rounded,
        Icons.more_horiz_rounded,
        Icons.payments_outlined,
        Icons.people_outline,
        Icons.person_add_outlined,
        Icons.person_search_outlined,
        Icons.restore,
        Icons.unarchive_outlined,
        Icons.undo_outlined,
      ];

      for (final icon in coreSharedWidgetIcons) {
        expect(registeredIcons, contains(icon));
      }
      for (final icon in financeSharedWidgetIcons) {
        expect(registeredIcons, contains(icon));
      }
    });

    test('exposes core practical semantic mappings directly', () {
      expect(DaywellIcons.add, equals(Icons.add));
      expect(DaywellIcons.delete, equals(Icons.delete_outline));
      expect(DaywellIcons.edit, equals(Icons.edit_outlined));
      expect(DaywellIcons.calendar, equals(Icons.calendar_today_outlined));
      expect(
        DaywellIcons.wallet,
        equals(Icons.account_balance_wallet_outlined),
      );
      expect(DaywellIcons.search, equals(Icons.search));
      expect(DaywellIcons.settings, equals(Icons.settings_outlined));
      expect(DaywellIcons.back, equals(Icons.arrow_back));
      expect(DaywellIcons.forward, equals(Icons.arrow_forward));
      expect(DaywellIcons.close, equals(Icons.close));
      expect(DaywellIcons.chevronRight, equals(Icons.chevron_right));
      expect(DaywellIcons.chevronLeft, equals(Icons.chevron_left));
    });
  });

  group('Stage 1.5 — DaywellIconSize Consistency', () {
    test('preserves legacy sizes and adds compact 18dp without duplicates', () {
      expect(DaywellIconSize.xs, equals(14.0));
      expect(DaywellIconSize.sm, equals(16.0));
      expect(DaywellIconSize.compact, equals(18.0));
      expect(DaywellIconSize.md, equals(20.0));
      expect(DaywellIconSize.lg, equals(24.0));
      expect(DaywellIconSize.xl, equals(36.0));
      expect(DaywellIconSize.hero, equals(48.0));

      const orderedSizes = <double>[
        DaywellIconSize.xs,
        DaywellIconSize.sm,
        DaywellIconSize.compact,
        DaywellIconSize.md,
        DaywellIconSize.lg,
        DaywellIconSize.xl,
        DaywellIconSize.hero,
      ];
      expect(orderedSizes.toSet().length, equals(orderedSizes.length));
      for (var i = 1; i < orderedSizes.length; i++) {
        expect(orderedSizes[i], greaterThan(orderedSizes[i - 1]));
      }
    });

    testWidgets('DaywellIcons render cleanly inside themed Icon widgets', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: DaywellTheme.forBrightness(Brightness.light),
          home: const Scaffold(
            body: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(DaywellIcons.wallet, size: DaywellIconSize.lg),
                Icon(DaywellIcons.chevronRight, size: DaywellIconSize.compact),
                Icon(DaywellIcons.search, size: DaywellIconSize.sm),
              ],
            ),
          ),
        ),
      );

      expect(find.byIcon(DaywellIcons.wallet), findsOneWidget);
      expect(find.byIcon(DaywellIcons.chevronRight), findsOneWidget);
      expect(find.byIcon(DaywellIcons.search), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}

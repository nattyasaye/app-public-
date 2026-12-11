import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:personal_management_app/application/notes/notes_state.dart';
import 'package:personal_management_app/core/theme/daywell_theme.dart';
import 'package:personal_management_app/ui/widgets/notes/notes_workspace_nav_panel.dart';
import 'package:personal_management_app/ui/widgets/shared_ui_widgets.dart';

Widget _wrapWithTheme(Widget child) {
  return MaterialApp(
    theme: DaywellTheme.forBrightness(Brightness.light),
    home: Scaffold(
      body: SizedBox(
        width: NotesWorkspaceNavPanel.sidebarWidth,
        child: child,
      ),
    ),
  );
}

void main() {
  group('Stage F2 — Shared Workspace Navigation Primitives', () {
    testWidgets(
      'DaywellWorkspaceNavSectionHeader renders label and optional trailing',
      (WidgetTester tester) async {
        const trailingKey = ValueKey<String>('section_trailing_btn');
        await tester.pumpWidget(
          _wrapWithTheme(
            Builder(
              builder: (BuildContext context) {
                final semantic = context.daywellColors;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DaywellWorkspaceNavSectionHeader(
                      label: 'QUICK ACCESS',
                      color: semantic.textMuted,
                    ),
                    DaywellWorkspaceNavSectionHeader(
                      label: 'SECTIONS',
                      color: semantic.textMuted,
                      trailing: const Icon(Icons.add, key: trailingKey),
                    ),
                  ],
                );
              },
            ),
          ),
        );

        final headerText = tester.widget<Text>(find.text('QUICK ACCESS'));
        expect(headerText.maxLines, 1);
        expect(headerText.overflow, TextOverflow.ellipsis);
        expect(headerText.style?.fontWeight, FontWeight.w700);
        expect(headerText.style?.letterSpacing, 1.0);
        expect(find.text('SECTIONS'), findsOneWidget);
        expect(find.byKey(trailingKey), findsOneWidget);
      },
    );

    testWidgets(
      'DaywellWorkspaceNavRow preserves unselected and selected appearance',
      (WidgetTester tester) async {
        const unselectedKey = ValueKey<String>('nav_row_unselected');
        const selectedKey = ValueKey<String>('nav_row_selected');
        late ColorScheme capturedScheme;
        late DaywellSemanticColors capturedSemantic;

        await tester.pumpWidget(
          _wrapWithTheme(
            Builder(
              builder: (BuildContext context) {
                final theme = Theme.of(context);
                capturedScheme = theme.colorScheme;
                capturedSemantic = context.daywellColors;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DaywellWorkspaceNavRow(
                      itemKey: unselectedKey,
                      label: 'Overview',
                      icon: Icons.dashboard_outlined,
                      count: 3,
                      isSelected: false,
                      colorScheme: capturedScheme,
                      semantic: capturedSemantic,
                      textTheme: theme.textTheme,
                      onTap: () {},
                    ),
                    DaywellWorkspaceNavRow(
                      itemKey: selectedKey,
                      label: 'Inbox',
                      icon: Icons.inbox_rounded,
                      count: 7,
                      isSelected: true,
                      colorScheme: capturedScheme,
                      semantic: capturedSemantic,
                      textTheme: theme.textTheme,
                      onTap: () {},
                    ),
                  ],
                );
              },
            ),
          ),
        );

        final unselectedMaterial = tester.widget<Material>(
          find
              .ancestor(
                of: find.byKey(unselectedKey),
                matching: find.byType(Material),
              )
              .first,
        );
        final selectedMaterial = tester.widget<Material>(
          find
              .ancestor(
                of: find.byKey(selectedKey),
                matching: find.byType(Material),
              )
              .first,
        );
        expect(unselectedMaterial.color, capturedSemantic.surfaceSubtle);
        expect(
          (unselectedMaterial.shape! as RoundedRectangleBorder).side,
          BorderSide.none,
        );
        expect(
          selectedMaterial.color,
          capturedScheme.primaryContainer.withValues(alpha: 0.78),
        );
        expect(
          (selectedMaterial.shape! as RoundedRectangleBorder).side,
          BorderSide(color: capturedScheme.primary.withValues(alpha: 0.35)),
        );

        final unselectedLabel = tester.widget<Text>(find.text('Overview'));
        final selectedLabel = tester.widget<Text>(find.text('Inbox'));
        expect(unselectedLabel.style?.fontWeight, FontWeight.w500);
        expect(unselectedLabel.style?.color, capturedSemantic.textPrimary);
        expect(unselectedLabel.maxLines, 1);
        expect(unselectedLabel.overflow, TextOverflow.ellipsis);
        expect(selectedLabel.style?.fontWeight, FontWeight.w700);
        expect(selectedLabel.style?.color, capturedScheme.onPrimaryContainer);

        final unselectedIcon = tester.widget<Icon>(
          find.descendant(
            of: find.byKey(unselectedKey),
            matching: find.byType(Icon),
          ),
        );
        final selectedIcon = tester.widget<Icon>(
          find.descendant(
            of: find.byKey(selectedKey),
            matching: find.byType(Icon),
          ),
        );
        expect(unselectedIcon.size, DaywellIconSize.sm);
        expect(unselectedIcon.color, capturedSemantic.textSecondary);
        expect(selectedIcon.color, capturedScheme.primary);

        final unselectedCountBox = tester.widget<Container>(
          find
              .ancestor(
                of: find.text('3'),
                matching: find.byType(Container),
              )
              .first,
        );
        final selectedCountBox = tester.widget<Container>(
          find
              .ancestor(
                of: find.text('7'),
                matching: find.byType(Container),
              )
              .first,
        );
        expect(unselectedCountBox.decoration, isNull);
        final selectedDecoration =
            selectedCountBox.decoration! as BoxDecoration;
        expect(
          selectedDecoration.color,
          capturedScheme.primary.withValues(alpha: 0.14),
        );
      },
    );

    testWidgets(
      'DaywellWorkspaceNavRow animates active indicator and enforces 48dp height',
      (WidgetTester tester) async {
        const rowKey = ValueKey<String>('nav_row_animated');
        var isSelected = false;
        var tapCount = 0;

        await tester.pumpWidget(
          _wrapWithTheme(
            StatefulBuilder(
              builder: (BuildContext context, StateSetter setState) {
                final theme = Theme.of(context);
                return DaywellWorkspaceNavRow(
                  itemKey: rowKey,
                  label: 'Destination with a very long label for truncation',
                  icon: Icons.folder_outlined,
                  count: 0,
                  isSelected: isSelected,
                  colorScheme: theme.colorScheme,
                  semantic: context.daywellColors,
                  textTheme: theme.textTheme,
                  onTap: () {
                    tapCount += 1;
                    setState(() => isSelected = !isSelected);
                  },
                );
              },
            ),
          ),
        );

        expect(
          tester.getSize(find.byKey(rowKey)).height,
          greaterThanOrEqualTo(48.0),
        );
        expect(find.text('0'), findsNothing);

        final indicatorFinder = find.descendant(
          of: find.byKey(rowKey),
          matching: find.byType(AnimatedContainer),
        );
        final indicatorWidget =
            tester.widget<AnimatedContainer>(indicatorFinder);
        expect(indicatorWidget.duration, const Duration(milliseconds: 160));
        expect(tester.getSize(indicatorFinder), const Size(3.0, 0.0));

        await tester.tap(find.byKey(rowKey));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 80));
        final midHeight = tester.getSize(indicatorFinder).height;
        expect(midHeight, greaterThan(0.0));
        expect(midHeight, lessThan(20.0));

        await tester.pumpAndSettle();
        expect(tapCount, 1);
        expect(tester.getSize(indicatorFinder), const Size(3.0, 20.0));
      },
    );

    testWidgets(
      'DaywellWorkspaceNavRow exposes button, selected state, and count semantics',
      (WidgetTester tester) async {
        final semanticsHandle = tester.ensureSemantics();
        try {
          const withCountKey = ValueKey<String>('nav_row_sem_count');
          const withoutCountKey = ValueKey<String>('nav_row_sem_plain');

          await tester.pumpWidget(
            _wrapWithTheme(
              Builder(
                builder: (BuildContext context) {
                  final theme = Theme.of(context);
                  final semantic = context.daywellColors;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DaywellWorkspaceNavRow(
                        itemKey: withCountKey,
                        label: 'Favorites',
                        icon: Icons.star_rounded,
                        count: 4,
                        isSelected: true,
                        colorScheme: theme.colorScheme,
                        semantic: semantic,
                        textTheme: theme.textTheme,
                        onTap: () {},
                      ),
                      DaywellWorkspaceNavRow(
                        itemKey: withoutCountKey,
                        label: 'Archive',
                        icon: Icons.archive_outlined,
                        count: 0,
                        isSelected: false,
                        colorScheme: theme.colorScheme,
                        semantic: semantic,
                        textTheme: theme.textTheme,
                        onTap: () {},
                      ),
                    ],
                  );
                },
              ),
            ),
          );

          final withCountData = tester
              .getSemantics(
                find
                    .ancestor(
                      of: find.byKey(withCountKey),
                      matching: find.byType(Semantics),
                    )
                    .first,
              )
              .getSemanticsData();
          expect(withCountData.hasFlag(SemanticsFlag.isButton), isTrue);
          expect(withCountData.hasFlag(SemanticsFlag.isSelected), isTrue);
          expect(withCountData.label, 'Favorites, 4');

          final withoutCountData = tester
              .getSemantics(
                find
                    .ancestor(
                      of: find.byKey(withoutCountKey),
                      matching: find.byType(Semantics),
                    )
                    .first,
              )
              .getSemanticsData();
          expect(withoutCountData.hasFlag(SemanticsFlag.isButton), isTrue);
          expect(withoutCountData.hasFlag(SemanticsFlag.isSelected), isFalse);
          expect(withoutCountData.label, 'Archive');
        } finally {
          semanticsHandle.dispose();
        }
      },
    );

    testWidgets(
      'DaywellWorkspaceActionSheetTile enforces 48dp height and handles tap',
      (WidgetTester tester) async {
        const tileKey = ValueKey<String>('sheet_action_tile');
        var tapped = false;

        await tester.pumpWidget(
          _wrapWithTheme(
            Builder(
              builder: (BuildContext context) {
                final semantic = context.daywellColors;
                return DaywellWorkspaceActionSheetTile(
                  itemKey: tileKey,
                  icon: Icons.edit_outlined,
                  iconColor: semantic.textSecondary,
                  label: 'Rename',
                  textColor: semantic.textPrimary,
                  onTap: () => tapped = true,
                );
              },
            ),
          ),
        );

        expect(
          tester.getSize(find.byKey(tileKey)).height,
          greaterThanOrEqualTo(48.0),
        );
        expect(find.text('Rename'), findsOneWidget);
        await tester.tap(find.byKey(tileKey));
        expect(tapped, isTrue);
      },
    );

    testWidgets(
      'NotesWorkspaceNavPanel renders shared primitives and fires callbacks',
      (WidgetTester tester) async {
        var favoritesTapped = false;
        var archiveTapped = false;

        await tester.pumpWidget(
          _wrapWithTheme(
            NotesWorkspaceNavPanel(
              moduleState: const NotesModuleState(),
              onSelectAllNotes: () {},
              onSelectFavorites: () => favoritesTapped = true,
              onSelectRecentlyOpened: () {},
              onSelectArchive: () => archiveTapped = true,
              onSelectTrash: () {},
              onSelectFolder: (_) {},
            ),
          ),
        );

        expect(
          find.byType(DaywellWorkspaceNavSectionHeader),
          findsNWidgets(3),
        );
        expect(find.byType(DaywellWorkspaceNavRow), findsNWidgets(5));
        expect(find.byKey(NotesWorkspaceNavPanel.allNotesKey), findsOneWidget);

        await tester.tap(find.byKey(NotesWorkspaceNavPanel.favoritesKey));
        await tester.tap(find.byKey(NotesWorkspaceNavPanel.archiveKey));
        expect(favoritesTapped, isTrue);
        expect(archiveTapped, isTrue);
      },
    );
  });
}

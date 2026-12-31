import '../../core/date/shared_date.dart';
import '../calendar/calendar_models.dart';
import '../calendar/calendar_view_helpers.dart';
import 'note_helpers.dart';
import 'note_models.dart';

class CalendarNoteLinkCandidate {
  final NoteEntity note;
  final String? linkedEventId;
  final String? linkedTaskId;
  final bool isLinkedToOtherModule;
  final bool hasExistingPrimaryLink;

  const CalendarNoteLinkCandidate({
    required this.note,
    this.linkedEventId,
    this.linkedTaskId,
    required this.isLinkedToOtherModule,
    required this.hasExistingPrimaryLink,
  });
}

/// Immutable, O(1)-lookup index of persisted Calendar-linked notes keyed by
/// normalized event ID.
///
/// Built in a single deterministic pass over the authoritative `notes` list so
/// Calendar UI surfaces never scan the full notes collection per event card or
/// per day cell.
class CalendarEventNoteIndex {
  final Map<String, Set<String>> noteIdsByEventId;
  final Map<String, int> countsByEventId;
  final int totalIndexedNotes;

  const CalendarEventNoteIndex({
    required this.noteIdsByEventId,
    required this.countsByEventId,
    required this.totalIndexedNotes,
  });

  const CalendarEventNoteIndex.empty()
      : noteIdsByEventId = const <String, Set<String>>{},
        countsByEventId = const <String, int>{},
        totalIndexedNotes = 0;

  bool get isEmpty => countsByEventId.isEmpty;

  /// Returns the deduplicated note count linked to [eventId] in O(1).
  int countForEvent(String eventId) {
    final cleanEventId = eventId.trim();
    if (cleanEventId.isEmpty) return 0;
    return countsByEventId[cleanEventId] ?? 0;
  }

  /// Returns the deduplicated note IDs linked to [eventId] in O(1).
  Set<String> noteIdsForEvent(String eventId) {
    final cleanEventId = eventId.trim();
    if (cleanEventId.isEmpty) return const <String>{};
    return noteIdsByEventId[cleanEventId] ?? const <String>{};
  }

  /// Returns the unique note count across [eventIds], preventing double-counting
  /// if an event ID repeats or multiple events reference the same note ID.
  int countUniqueNotesForEvents(Iterable<String> eventIds) {
    if (countsByEventId.isEmpty) return 0;
    final uniqueNoteIds = <String>{};
    for (final rawEventId in eventIds) {
      final cleanEventId = rawEventId.trim();
      if (cleanEventId.isEmpty) continue;
      final ids = noteIdsByEventId[cleanEventId];
      if (ids != null && ids.isNotEmpty) {
        uniqueNoteIds.addAll(ids);
      }
    }
    return uniqueNoteIds.length;
  }
}

/// Immutable, O(1)-lookup index of Calendar-linked notes keyed by canonical
/// Julian Day Number (`CalendarDate.jdn`).
///
/// Using JDN ensures Ethiopian, Gregorian, and Pagume 5/6 representations of
/// the same civil day always resolve to the exact same count.
///
/// Current domain limitation: Daywell's `NoteEntity` stores polymorphic event
/// links (`linkedModule = 'calendar'`, `linkedId = event.id`) and has no
/// standalone date-link field, so date-level counts derive strictly from notes
/// linked to calendar events occurring on that civil day.
class CalendarDateNoteIndex {
  final Map<int, Set<String>> noteIdsByJdn;
  final Map<int, int> countsByJdn;

  const CalendarDateNoteIndex({
    required this.noteIdsByJdn,
    required this.countsByJdn,
  });

  const CalendarDateNoteIndex.empty()
      : noteIdsByJdn = const <int, Set<String>>{},
        countsByJdn = const <int, int>{};

  bool get isEmpty => countsByJdn.isEmpty;

  /// Returns the deduplicated linked note count for Julian Day Number [jdn].
  int countForJdn(int jdn) => countsByJdn[jdn] ?? 0;

  /// Returns the deduplicated linked note count for [date].
  int countForDate(CalendarDate date) => countsByJdn[date.jdn] ?? 0;

  /// Returns the deduplicated linked note IDs for [date].
  Set<String> noteIdsForDate(CalendarDate date) =>
      noteIdsByJdn[date.jdn] ?? const <String>{};
}

/// Pure-Dart domain helpers for Calendar Event–Notes relationships reusing
/// `linkedModule = 'calendar'` and `linkedId`.
abstract final class CalendarNotesHelper {
  static bool isNoteLinkedToEvent(NoteEntity note, String eventId) {
    final cleanEventId = eventId.trim();
    if (cleanEventId.isEmpty || note.isTrashed) return false;
    return note.linkedModule == NoteEntity.calendarLinkModule &&
        note.linkedId == cleanEventId;
  }

  static List<NoteEntity> getNotesForEvent(
    Iterable<NoteEntity> notes,
    String eventId, {
    bool includeArchived = true,
    bool includeTrashed = false,
  }) {
    final cleanEventId = eventId.trim();
    if (cleanEventId.isEmpty) return const <NoteEntity>[];

    final matched = notes.where((note) {
      if (!includeTrashed && note.isTrashed) return false;
      if (note.linkedModule != NoteEntity.calendarLinkModule ||
          note.linkedId != cleanEventId) {
        return false;
      }
      if (!includeArchived && note.isArchived && !note.isTrashed) return false;
      return true;
    }).toList();

    matched.sort((a, b) {
      if (a.isArchived != b.isArchived) {
        return a.isArchived ? 1 : -1;
      }
      return NoteDomainHelpers.compareNotes(
        a,
        b,
        sortBy: NoteSortMode.recent,
        pinFirst: true,
      );
    });
    return List<NoteEntity>.unmodifiable(matched);
  }

  static int countNotesForEvent(
    Iterable<NoteEntity> notes,
    String eventId, {
    bool includeArchived = true,
  }) {
    return getNotesForEvent(
      notes,
      eventId,
      includeArchived: includeArchived,
      includeTrashed: false,
    ).length;
  }

  /// Indexes all Calendar-linked notes by trimmed event ID in a single O(N)
  /// pass while following the exact lifecycle rules of [countNotesForEvent]:
  /// - excludes trashed notes unless [includeTrashed] is true
  /// - includes non-trashed archived notes unless [includeArchived] is false
  /// - ignores unlinked notes and notes linked to other modules
  /// - deduplicates by `note.id` so duplicate references are never double-counted
  static CalendarEventNoteIndex buildEventNoteIndex(
    Iterable<NoteEntity> notes, {
    bool includeArchived = true,
    bool includeTrashed = false,
  }) {
    final idsByEvent = <String, Set<String>>{};
    final seenNoteIds = <String>{};
    for (final note in notes) {
      if (!includeTrashed && note.isTrashed) continue;
      if (!includeArchived && note.isArchived && !note.isTrashed) continue;
      if (note.linkedModule != NoteEntity.calendarLinkModule) continue;
      final cleanEventId = note.linkedId?.trim() ?? '';
      if (cleanEventId.isEmpty) continue;
      final cleanNoteId = note.id.trim();
      final dedupKey = cleanNoteId.isNotEmpty
          ? cleanNoteId
          : 'anon:$cleanEventId:${identityHashCode(note)}';
      if (!seenNoteIds.add(dedupKey)) continue;
      final bucket = idsByEvent.putIfAbsent(cleanEventId, () => <String>{});
      bucket.add(dedupKey);
    }
    if (idsByEvent.isEmpty) {
      return const CalendarEventNoteIndex.empty();
    }
    final sortedEventIds = idsByEvent.keys.toList()..sort();
    final frozenIdsByEvent = <String, Set<String>>{};
    final frozenCountsByEvent = <String, int>{};
    var total = 0;
    for (final eventId in sortedEventIds) {
      final sortedNoteIds = idsByEvent[eventId]!.toList()..sort();
      final frozenSet = Set<String>.unmodifiable(sortedNoteIds);
      frozenIdsByEvent[eventId] = frozenSet;
      frozenCountsByEvent[eventId] = frozenSet.length;
      total += frozenSet.length;
    }
    return CalendarEventNoteIndex(
      noteIdsByEventId: Map<String, Set<String>>.unmodifiable(frozenIdsByEvent),
      countsByEventId: Map<String, int>.unmodifiable(frozenCountsByEvent),
      totalIndexedNotes: total,
    );
  }

  /// Projects [eventNoteIndex] across [events] within [range] into a
  /// canonical JDN-keyed [CalendarDateNoteIndex].
  ///
  /// Uses [CalendarEventEntity.occurrencesInRange] so recurring and multi-day
  /// events match Month view cells exactly across Ethiopian, Gregorian, and
  /// Pagume 5/6 boundaries without scanning notes per day cell.
  static CalendarDateNoteIndex buildDateNoteIndex({
    required CalendarEventNoteIndex eventNoteIndex,
    required Iterable<CalendarEventEntity> events,
    required DateRange range,
    String categoryFilter = 'all',
  }) {
    if (eventNoteIndex.isEmpty) {
      return const CalendarDateNoteIndex.empty();
    }
    final idsByJdn = <int, Set<String>>{};
    final minJdn = range.start.jdn;
    final maxJdn = range.end.jdn;
    for (final ev in events) {
      final cleanId = ev.id.trim();
      if (cleanId.isEmpty || ev.title.trim().isEmpty) continue;
      if (!CalendarViewHelpers.matchesCategoryFilter(
        ev.category,
        categoryFilter,
      )) {
        continue;
      }
      final noteIds = eventNoteIndex.noteIdsForEvent(cleanId);
      if (noteIds.isEmpty) continue;
      for (final occ in ev.occurrencesInRange(range)) {
        final startJdn =
            occ.startDate.jdn < minJdn ? minJdn : occ.startDate.jdn;
        final endJdn = occ.endDate.jdn > maxJdn ? maxJdn : occ.endDate.jdn;
        for (var jdn = startJdn; jdn <= endJdn; jdn++) {
          final bucket = idsByJdn.putIfAbsent(jdn, () => <String>{});
          bucket.addAll(noteIds);
        }
      }
    }
    if (idsByJdn.isEmpty) {
      return const CalendarDateNoteIndex.empty();
    }
    final sortedJdns = idsByJdn.keys.toList()..sort();
    final frozenIdsByJdn = <int, Set<String>>{};
    final frozenCountsByJdn = <int, int>{};
    for (final jdn in sortedJdns) {
      final sortedNoteIds = idsByJdn[jdn]!.toList()..sort();
      final frozenSet = Set<String>.unmodifiable(sortedNoteIds);
      frozenIdsByJdn[jdn] = frozenSet;
      frozenCountsByJdn[jdn] = frozenSet.length;
    }
    return CalendarDateNoteIndex(
      noteIdsByJdn: Map<int, Set<String>>.unmodifiable(frozenIdsByJdn),
      countsByJdn: Map<int, int>.unmodifiable(frozenCountsByJdn),
    );
  }

  static List<CalendarNoteLinkCandidate> getAvailableNotesForEventLink(
    Iterable<NoteEntity> notes,
    String eventId, {
    String query = '',
  }) {
    final cleanEventId = eventId.trim();
    final trimmedQuery = query.trim();

    final filtered = notes.where((note) {
      if (note.isTrashed) return false;
      if (isNoteLinkedToEvent(note, cleanEventId)) return false;
      if (trimmedQuery.isNotEmpty && !note.matchesQuery(trimmedQuery)) {
        return false;
      }
      return true;
    }).toList();

    filtered.sort((a, b) {
      final aHasLink = a.linkedModule != null && a.linkedId != null;
      final bHasLink = b.linkedModule != null && b.linkedId != null;
      if (aHasLink != bHasLink) return aHasLink ? 1 : -1;
      if (a.isArchived != b.isArchived) return a.isArchived ? 1 : -1;
      return b.updatedAt.compareTo(a.updatedAt);
    });

    return List<CalendarNoteLinkCandidate>.unmodifiable(
      filtered.map((note) {
        final hasLink = note.linkedModule != null && note.linkedId != null;
        return CalendarNoteLinkCandidate(
          note: note,
          linkedEventId: note.linkedCalendarEventId,
          linkedTaskId: note.linkedTaskId,
          isLinkedToOtherModule: note.linkedModule != null &&
              note.linkedModule != NoteEntity.calendarLinkModule &&
              note.linkedId != null,
          hasExistingPrimaryLink: hasLink,
        );
      }),
    );
  }

  static CalendarEventEntity? findLinkedEvent(
    NoteEntity note,
    Iterable<CalendarEventEntity> events,
  ) {
    final eventId = note.linkedCalendarEventId;
    if (eventId == null) return null;
    for (final ev in events) {
      if (ev.id == eventId) return ev;
    }
    return null;
  }

  static Map<String, String> buildEventTitlesById(
    Iterable<CalendarEventEntity> events,
  ) {
    final map = <String, String>{};
    for (final ev in events) {
      final cleanId = ev.id.trim();
      final cleanTitle = ev.title.trim();
      if (cleanId.isNotEmpty && cleanTitle.isNotEmpty) {
        map[cleanId] = cleanTitle;
      }
    }
    return Map<String, String>.unmodifiable(map);
  }

  static String buildDefaultEventNoteTitle(CalendarEventEntity event) {
    final cleanTitle = event.title.trim();
    if (cleanTitle.isEmpty) return 'Event Note';
    return NoteEntity.clampTitle('$cleanTitle — Notes');
  }

  static String buildContentPreview(String content, {int maxLength = 140}) {
    return NoteDomainHelpers.buildContentPreview(content, maxLength: maxLength);
  }
}

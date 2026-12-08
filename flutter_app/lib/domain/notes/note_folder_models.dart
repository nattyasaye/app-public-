import 'dart:convert';
import '../../core/date/shared_date.dart';

/// Deterministic built-in folder constants and legacy category ID mapping
/// for Daywell Notes nested folders (Schema v17).
///
/// Pure Dart: zero Flutter widget or Drift SQLite imports.
class BuiltInNoteFolderSpec {
  final String id;
  final String name;
  final String legacyCategory;
  final int sortOrder;

  const BuiltInNoteFolderSpec({
    required this.id,
    required this.name,
    required this.legacyCategory,
    required this.sortOrder,
  });
}

class BuiltInNoteFolderIds {
  const BuiltInNoteFolderIds._();

  static const String general = 'folder-general';
  static const String reference = 'folder-reference';
  static const String reflection = 'folder-reflection';
  static const String learning = 'folder-learning';

  static const List<BuiltInNoteFolderSpec> definitions =
      <BuiltInNoteFolderSpec>[
    BuiltInNoteFolderSpec(
      id: general,
      name: 'General',
      legacyCategory: 'general',
      sortOrder: 0,
    ),
    BuiltInNoteFolderSpec(
      id: reference,
      name: 'Reference',
      legacyCategory: 'reference',
      sortOrder: 1,
    ),
    BuiltInNoteFolderSpec(
      id: reflection,
      name: 'Reflection',
      legacyCategory: 'reflection',
      sortOrder: 2,
    ),
    BuiltInNoteFolderSpec(
      id: learning,
      name: 'Learning',
      legacyCategory: 'learning',
      sortOrder: 3,
    ),
  ];

  static const Set<String> allIds = <String>{
    general,
    reference,
    reflection,
    learning,
  };

  static bool isProtectedSystemId(String? folderId) {
    final trimmed = folderId?.trim();
    return trimmed != null && allIds.contains(trimmed);
  }

  /// Resolves built-in legacy categories (`general`, `reference`, `reflection`,
  /// `learning`, plus null/empty -> `general`) case-insensitively to their
  /// deterministic built-in folder ID. Returns `null` for custom categories.
  static String? builtInFolderIdForCategory(String? rawCategory) {
    final key = (rawCategory ?? '').trim().toLowerCase();
    if (key.isEmpty || key == 'general') return general;
    if (key == 'reference') return reference;
    if (key == 'reflection') return reflection;
    if (key == 'learning') return learning;
    return null;
  }

  /// Deterministically maps a legacy category/folder string to a folder ID.
  ///
  /// Built-in names map to `folder-general`..`folder-learning`.
  /// Custom names are keyed on their exact trimmed UTF-8 bytes encoded as
  /// lowercase hex (`folder-legacy-<hex>`) so two genuinely distinct folder
  /// names (e.g. `work_notes` vs `work notes`, or `Work` vs `work`) never
  /// silently collide or merge.
  static String legacyFolderIdForName(String rawName) {
    final trimmed = rawName.trim();
    final builtIn = builtInFolderIdForCategory(trimmed);
    if (builtIn != null) return builtIn;

    final bytes = utf8.encode(trimmed);
    final hexBuffer = StringBuffer();
    for (final b in bytes) {
      hexBuffer.write(b.toRadixString(16).padLeft(2, '0'));
    }
    return 'folder-legacy-$hexBuffer';
  }
}

/// Pure domain model for a nested Note folder record.
class NoteFolderEntity {
  final String id;
  final String name;
  final String? parentId;
  final int sortOrder;
  final bool isSystem;
  final DateTime createdAt;
  final DateTime updatedAt;

  NoteFolderEntity({
    required String id,
    required String name,
    String? parentId,
    this.sortOrder = 0,
    this.isSystem = false,
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : id = id.trim(),
        name = name.trim(),
        parentId = _normalizeNullableId(parentId),
        createdAt = (createdAt ?? EthiopiaClock.nowUtc()).toUtc(),
        updatedAt = (updatedAt ?? createdAt ?? EthiopiaClock.nowUtc()).toUtc();

  static String? _normalizeNullableId(String? raw) {
    final trimmed = raw?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed;
  }

  bool get isRoot => parentId == null;

  bool get isProtected =>
      isSystem || BuiltInNoteFolderIds.isProtectedSystemId(id);

  NoteFolderEntity copyWith({
    String? name,
    String? parentId,
    bool clearParentId = false,
    int? sortOrder,
    bool? isSystem,
    DateTime? updatedAt,
  }) {
    return NoteFolderEntity(
      id: id,
      name: name ?? this.name,
      parentId: clearParentId ? null : (parentId ?? this.parentId),
      sortOrder: sortOrder ?? this.sortOrder,
      isSystem: isSystem ?? this.isSystem,
      createdAt: createdAt,
      updatedAt: updatedAt ?? EthiopiaClock.nowUtc(),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'name': name,
        'parentId': parentId,
        'sortOrder': sortOrder,
        'isSystem': isSystem,
        'createdAt': EthiopiaClock.toUtcIsoString(createdAt),
        'updatedAt': EthiopiaClock.toUtcIsoString(updatedAt),
      };

  factory NoteFolderEntity.fromJson(Map<String, dynamic> json) {
    final created =
        EthiopiaClock.tryParseInstantUtc(json['createdAt']?.toString());
    final updated =
        EthiopiaClock.tryParseInstantUtc(json['updatedAt']?.toString());
    return NoteFolderEntity(
      id: json['id']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      parentId: json['parentId']?.toString(),
      sortOrder: json['sortOrder'] is int
          ? json['sortOrder'] as int
          : int.tryParse(json['sortOrder']?.toString() ?? '') ?? 0,
      isSystem: json['isSystem'] == true,
      createdAt: created,
      updatedAt: updated ?? created,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is NoteFolderEntity &&
        other.id == id &&
        other.name == name &&
        other.parentId == parentId &&
        other.sortOrder == sortOrder &&
        other.isSystem == isSystem &&
        other.createdAt == createdAt &&
        other.updatedAt == updatedAt;
  }

  @override
  int get hashCode => Object.hash(
        id,
        name,
        parentId,
        sortOrder,
        isSystem,
        createdAt,
        updatedAt,
      );
}

import 'dart:convert';

import '../../core/crypto/sha256_digest.dart';
import '../../core/date/shared_date.dart';
import '../../core/interfaces/platform_service_interfaces.dart';
import '../../core/snapshot_version_policy.dart';

/// Validated metadata and snapshot extracted from an unencrypted `.daywell`
/// backup envelope.
class ValidatedBackupEnvelope {
  final String format;
  final int formatVersion;
  final String appVersion;
  final int schemaVersion;
  final String? createdAtUtc;
  final String checksumSha256;
  final Map<String, dynamic> snapshot;

  const ValidatedBackupEnvelope({
    required this.format,
    required this.formatVersion,
    required this.appVersion,
    required this.schemaVersion,
    this.createdAtUtc,
    required this.checksumSha256,
    required this.snapshot,
  });
}

/// Unencrypted `.daywell` backup engine.
///
/// Implements:
/// - Plaintext Portable Envelope: `header` + `snapshot` JSON structure
/// - Integrity: SHA-256 digest computed over deterministic sorted-key canonical
///   UTF-8 JSON of `snapshot` and verified fail-closed before restore
/// - Legacy Protection: Explicitly detects and rejects obsolete encrypted
///   `.daywell` (`personal_mgmt_encrypted_backup` / PBKDF2 / AES-GCM) backups
class DaywellBackupService {
  static const String supportedFormat = 'daywell_unencrypted_backup';
  static const int supportedFormatVersion = 2;
  static const String legacyEncryptedFormat = 'personal_mgmt_encrypted_backup';
  static const int minSupportedCanonicalSchemaVersion =
      SnapshotVersionPolicy.minSupportedCanonicalSchemaVersion;
  static const int maxSupportedCanonicalSchemaVersion =
      SnapshotVersionPolicy.maxSupportedCanonicalSchemaVersion;
  static const int legacyOmittedSnapshotVersion =
      SnapshotVersionPolicy.legacyOmittedSnapshotVersion;
  static const int minSupportedSnapshotFormatVersion =
      SnapshotVersionPolicy.minSupportedSnapshotFormatVersion;
  static const int maxSupportedSnapshotFormatVersion =
      SnapshotVersionPolicy.maxSupportedSnapshotFormatVersion;
  static const int maxSupportedDatabaseSchemaVersion =
      SnapshotVersionPolicy.maxSupportedDatabaseSchemaVersion;
  static const String currentAppVersion = '1.0.2+3';
  static const String unsupportedEncryptedBackupMessage =
      'This .daywell file uses the deprecated encrypted backup format '
      '(PBKDF2-HMAC-SHA256 / AES-GCM-256), which is no longer supported or '
      'restorable under Daywell\'s unencrypted backup system.';
  static final RegExp _sha256HexPattern = RegExp(r'^[0-9a-fA-F]{64}$');

  /// Serializes a canonical database JSON snapshot directly into an
  /// unencrypted `.daywell` envelope with SHA-256 integrity metadata.
  Future<String> createBackupPayload({
    required String rawDatabaseJson,
    required int schemaVersion,
  }) async {
    return createBackupPayloadSync(
      rawDatabaseJson: rawDatabaseJson,
      schemaVersion: schemaVersion,
    );
  }

  /// Synchronous variant of [createBackupPayload].
  String createBackupPayloadSync({
    required String rawDatabaseJson,
    required int schemaVersion,
  }) {
    final dynamic parsed;
    try {
      parsed = jsonDecode(rawDatabaseJson);
    } on FormatException {
      throw const BackupValidationException(
        BackupFailureKind.invalidPayload,
        'Backup snapshot payload is not valid JSON.',
      );
    }
    if (parsed is! Map<String, dynamic>) {
      throw const BackupValidationException(
        BackupFailureKind.invalidPayload,
        'Backup snapshot payload must be a JSON object.',
      );
    }

    final canonicalSnapshotJson = Sha256Digest.canonicalJsonEncode(parsed);
    final checksumHex = Sha256Digest.utf8Hex(canonicalSnapshotJson);

    final envelope = <String, dynamic>{
      'header': <String, dynamic>{
        'format': supportedFormat,
        'format_version': supportedFormatVersion,
        'app_version': currentAppVersion,
        'schema_version': schemaVersion,
        'created_at_utc': EthiopiaClock.nowUtc().toIso8601String(),
        'checksum_sha256': checksumHex,
      },
      'snapshot': parsed,
    };

    return jsonEncode(envelope);
  }

  /// Detects legacy PBKDF2/AES-GCM encrypted `.daywell` envelope maps so
  /// callers never attempt to parse them as unencrypted backups.
  static bool isLegacyEncryptedEnvelopeMap(Map<String, dynamic> decoded) {
    if (decoded.containsKey('ciphertext_base64')) {
      return true;
    }
    final rawHeader = decoded['header'];
    if (rawHeader is Map) {
      final format = rawHeader['format']?.toString().trim();
      if (format == legacyEncryptedFormat) {
        return true;
      }
      if (rawHeader.containsKey('kdf') ||
          rawHeader.containsKey('salt_base64') ||
          rawHeader.containsKey('nonce_base64') ||
          rawHeader.containsKey('mac_base64') ||
          rawHeader.containsKey('iterations')) {
        return true;
      }
    }
    return false;
  }

  /// Validates the `.daywell` unencrypted envelope header, SHA-256 integrity
  /// digest, and inner canonical snapshot schema bounds fail-closed before
  /// database quarantine or mutation.
  static ValidatedBackupEnvelope validateAndParseEnvelope(
    String backupEnvelopeJson,
  ) {
    final dynamic decodedEnvelope;
    try {
      decodedEnvelope = jsonDecode(backupEnvelopeJson);
    } on FormatException {
      throw const BackupValidationException(
        BackupFailureKind.invalidBackupHeader,
        'Invalid backup file: not a valid JSON envelope.',
      );
    }

    if (decodedEnvelope is! Map<String, dynamic>) {
      throw const BackupValidationException(
        BackupFailureKind.invalidBackupHeader,
        'Invalid backup envelope: expected a JSON object.',
      );
    }

    if (isLegacyEncryptedEnvelopeMap(decodedEnvelope)) {
      throw const BackupValidationException(
        BackupFailureKind.unsupportedEncryptedBackup,
        unsupportedEncryptedBackupMessage,
      );
    }

    final rawHeader = decodedEnvelope['header'];
    if (rawHeader is! Map<String, dynamic>) {
      throw const BackupValidationException(
        BackupFailureKind.invalidBackupHeader,
        'Backup envelope is missing a valid header object.',
      );
    }

    final format = rawHeader['format'];
    if (format is! String || format.trim().isEmpty) {
      throw const BackupValidationException(
        BackupFailureKind.invalidBackupHeader,
        'Backup header is missing a valid format identifier.',
      );
    }
    if (format != supportedFormat) {
      throw BackupValidationException(
        BackupFailureKind.invalidBackupHeader,
        'Unsupported backup format "$format". Expected "$supportedFormat".',
      );
    }

    if (!rawHeader.containsKey('format_version')) {
      throw const BackupValidationException(
        BackupFailureKind.invalidBackupHeader,
        'Backup header is missing format_version.',
      );
    }
    final formatVersion = rawHeader['format_version'];
    if (formatVersion is! int) {
      throw const BackupValidationException(
        BackupFailureKind.invalidBackupHeader,
        'Backup header format_version must be an integer.',
      );
    }
    if (formatVersion != supportedFormatVersion) {
      throw BackupValidationException(
        BackupFailureKind.unsupportedFormatVersion,
        'Unsupported backup format_version $formatVersion. '
        'Only format_version $supportedFormatVersion is supported.',
      );
    }

    if (!rawHeader.containsKey('schema_version')) {
      throw const BackupValidationException(
        BackupFailureKind.invalidBackupHeader,
        'Backup header is missing schema_version.',
      );
    }
    final schemaVersion = rawHeader['schema_version'];
    if (schemaVersion is! int) {
      throw const BackupValidationException(
        BackupFailureKind.invalidSnapshotVersion,
        'Backup header schema_version must be a valid integer.',
      );
    }
    if (schemaVersion < 0) {
      throw BackupValidationException(
        BackupFailureKind.invalidSnapshotVersion,
        'Invalid backup schema_version $schemaVersion: cannot be negative.',
      );
    }
    if (schemaVersion > maxSupportedCanonicalSchemaVersion) {
      throw BackupValidationException(
        BackupFailureKind.unsupportedFutureSchema,
        'Unsupported future backup schema_version $schemaVersion '
        '(maximum supported version is $maxSupportedCanonicalSchemaVersion). '
        'Update Daywell before restoring this backup.',
      );
    }
    if (schemaVersion < minSupportedCanonicalSchemaVersion) {
      throw BackupValidationException(
        BackupFailureKind.invalidSnapshotVersion,
        'Unsupported backup schema_version $schemaVersion '
        '(supported canonical versions are '
        '$minSupportedCanonicalSchemaVersion..$maxSupportedCanonicalSchemaVersion).',
      );
    }

    final appVersion = rawHeader['app_version'];
    if (appVersion != null && appVersion is! String) {
      throw const BackupValidationException(
        BackupFailureKind.invalidBackupHeader,
        'Backup header app_version must be a string.',
      );
    }

    final createdAtUtc = rawHeader['created_at_utc'];
    if (createdAtUtc != null && createdAtUtc is! String) {
      throw const BackupValidationException(
        BackupFailureKind.invalidBackupHeader,
        'Backup header created_at_utc must be a string.',
      );
    }

    final rawChecksum = rawHeader['checksum_sha256'];
    if (rawChecksum is! String ||
        !_sha256HexPattern.hasMatch(rawChecksum.trim())) {
      throw const BackupValidationException(
        BackupFailureKind.invalidBackupHeader,
        'Backup header checksum_sha256 must be a valid 64-character SHA-256 hex digest.',
      );
    }
    final normalizedChecksum = rawChecksum.trim().toLowerCase();

    final rawSnapshot = decodedEnvelope['snapshot'];
    if (rawSnapshot is! Map<String, dynamic>) {
      throw const BackupValidationException(
        BackupFailureKind.invalidPayload,
        'Backup envelope is missing a valid snapshot object.',
      );
    }

    final canonicalSnapshotJson = Sha256Digest.canonicalJsonEncode(rawSnapshot);
    final actualChecksum =
        Sha256Digest.utf8Hex(canonicalSnapshotJson).toLowerCase();
    if (actualChecksum != normalizedChecksum) {
      throw const BackupValidationException(
        BackupFailureKind.integrityFailure,
        'Backup integrity check failed: SHA-256 checksum mismatch.',
      );
    }

    SnapshotVersionPolicy.parseAndValidate(
      rawSnapshot,
      expectedHeaderVersion: schemaVersion,
    );

    return ValidatedBackupEnvelope(
      format: format,
      formatVersion: formatVersion,
      appVersion: (appVersion as String?) ?? currentAppVersion,
      schemaVersion: schemaVersion,
      createdAtUtc: createdAtUtc as String?,
      checksumSha256: normalizedChecksum,
      snapshot: rawSnapshot,
    );
  }

  /// Validates an unencrypted `.daywell` backup envelope and returns its
  /// verified canonical snapshot map.
  Future<Map<String, dynamic>> extractValidatedSnapshot(
    String backupEnvelopeJson,
  ) async {
    return validateAndParseEnvelope(backupEnvelopeJson).snapshot;
  }

  /// Validates an unencrypted `.daywell` backup envelope and returns its
  /// verified canonical snapshot JSON string.
  Future<String> extractValidatedSnapshotJson(
    String backupEnvelopeJson,
  ) async {
    final envelope = validateAndParseEnvelope(backupEnvelopeJson);
    return jsonEncode(envelope.snapshot);
  }

  /// Validates an unencrypted `.daywell` backup envelope and returns its
  /// verified canonical snapshot JSON string.
  Future<String> restoreBackupPayload({
    required String backupEnvelopeJson,
  }) {
    return extractValidatedSnapshotJson(backupEnvelopeJson);
  }
}

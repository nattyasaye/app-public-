/**
 * Unencrypted `.daywell` Backup Envelope & Integrity Verification Engine.
 * 100% Offline-First implementation aligned with Flutter/Dart `DaywellBackupService`.
 *
 * Format v2 stores plaintext JSON snapshots alongside a deterministic canonical
 * SHA-256 checksum. Legacy encrypted PBKDF2-HMAC-SHA256 / AES-GCM-256 envelopes
 * are explicitly detected and rejected fail-closed.
 */

import {
  BackupFailureKind,
  BackupValidationError,
  LocalDatabaseState,
} from './backupTypes';
import { EthiopiaClock } from './date';
import { sha256HexSync } from './financeSms';

export { BackupValidationError } from './backupTypes';
export type {
  BackupErrorInfo,
  BackupFailureKind,
  LocalDatabaseState,
} from './backupTypes';

export const UNENCRYPTED_BACKUP_FORMAT = 'daywell_unencrypted_backup' as const;
export const LEGACY_ENCRYPTED_BACKUP_FORMAT = 'personal_mgmt_encrypted_backup' as const;
export const SUPPORTED_BACKUP_FORMAT_VERSION = 2;
export const SUPPORTED_WEB_LOCAL_BACKUP_VERSION = 3;
export const UNSUPPORTED_ENCRYPTED_BACKUP_MESSAGE =
  'Encrypted PBKDF2/AES-GCM (.daywell) backups from older app versions are no longer supported or restorable. Export a fresh unencrypted .daywell backup instead.';

const SHA256_HEX_REGEX = /^[0-9a-fA-F]{64}$/;

const LEGACY_ENCRYPTION_HEADER_FIELDS = [
  'kdf',
  'salt_base64',
  'nonce_base64',
  'mac_base64',
  'iterations',
] as const;

export interface BackupEnvelopeHeader {
  format: 'daywell_unencrypted_backup';
  format_version: number;
  app_version: string;
  schema_version: number;
  created_at_utc: string;
  checksum_sha256: string;
}

export interface BackupEnvelope {
  header: BackupEnvelopeHeader;
  snapshot: Record<string, unknown>;
}

export interface ValidatedBackupEnvelope {
  envelope: BackupEnvelope;
  snapshot: Record<string, unknown>;
  checksumSha256: string;
}

export interface BackupHistoryItem {
  id: string;
  timestampUtc: string;
  filename: string;
  sizeBytes: number;
  checksumSha256: string;
  isEncrypted: boolean;
  type: 'export' | 'restore';
  status: 'verified' | 'restored' | 'failed';
  entityCounts: {
    tasks: number;
    projects: number;
    transactions: number;
    commitments: number;
    notes: number;
    reminders: number;
  };
}

function isPlainObject(value: unknown): value is Record<string, unknown> {
  return value !== null && typeof value === 'object' && !Array.isArray(value);
}

/**
 * Deterministic recursive key-sorted compact JSON encoder matching
 * Flutter `Sha256Digest.canonicalJsonEncode`.
 */
export function canonicalJsonEncode(value: unknown): string {
  if (value === null || value === undefined) {
    return 'null';
  }
  if (typeof value === 'boolean' || typeof value === 'number' || typeof value === 'string') {
    return JSON.stringify(value);
  }
  if (Array.isArray(value)) {
    return `[${value.map((item) => canonicalJsonEncode(item)).join(',')}]`;
  }
  if (typeof value === 'object') {
    const obj = value as Record<string, unknown>;
    const keys = Object.keys(obj)
      .filter((key) => obj[key] !== undefined)
      .sort();
    const entries = keys.map(
      (key) => `${JSON.stringify(key)}:${canonicalJsonEncode(obj[key])}`
    );
    return `{${entries.join(',')}}`;
  }
  return JSON.stringify(value);
}

function toHex(buffer: ArrayBuffer): string {
  const bytes = new Uint8Array(buffer);
  return Array.from(bytes)
    .map((b) => b.toString(16).padStart(2, '0'))
    .join('');
}

/**
 * Computes SHA-256 checksum hex string for raw bytes.
 */
export async function computeSha256Bytes(bytes: Uint8Array): Promise<string> {
  if (typeof crypto !== 'undefined' && crypto.subtle) {
    const buffer = await crypto.subtle.digest('SHA-256', bytes.buffer as ArrayBuffer);
    return toHex(buffer);
  }
  const text = new TextDecoder('utf-8').decode(bytes);
  return sha256HexSync(text);
}

/**
 * Computes SHA-256 checksum hex string for a given text payload.
 */
export async function computeSha256(text: string): Promise<string> {
  return sha256HexSync(text);
}

/**
 * Explicitly detects obsolete PBKDF2/AES-GCM encrypted `.daywell` envelopes.
 * Legacy encrypted backups are never treated as plaintext or decrypted.
 */
export function isLegacyEncryptedEnvelope(parsed: unknown): boolean {
  if (!isPlainObject(parsed)) {
    return false;
  }
  if (Object.prototype.hasOwnProperty.call(parsed, 'ciphertext_base64')) {
    return true;
  }
  const rawHeader = parsed.header;
  if (!isPlainObject(rawHeader)) {
    return false;
  }
  if (rawHeader.format === LEGACY_ENCRYPTED_BACKUP_FORMAT) {
    return true;
  }
  return LEGACY_ENCRYPTION_HEADER_FIELDS.some((field) =>
    Object.prototype.hasOwnProperty.call(rawHeader, field)
  );
}

export function isUnencryptedBackupEnvelope(parsed: unknown): boolean {
  if (!isPlainObject(parsed)) {
    return false;
  }
  if (isLegacyEncryptedEnvelope(parsed)) {
    return false;
  }
  const rawHeader = parsed.header;
  return (
    isPlainObject(rawHeader) &&
    (rawHeader.format === UNENCRYPTED_BACKUP_FORMAT ||
      Object.prototype.hasOwnProperty.call(parsed, 'snapshot'))
  );
}

/**
 * Validates `.daywell` unencrypted backup envelope headers fail-closed before restore.
 */
export function validateBackupEnvelopeHeader(
  envelopeString: string,
  options: { enforceWebLocalSchemaV3?: boolean } = { enforceWebLocalSchemaV3: true }
): ValidatedBackupEnvelope {
  let parsedEnvelope: unknown;
  try {
    parsedEnvelope = JSON.parse(envelopeString);
  } catch {
    throw new BackupValidationError(
      'invalid_backup_header',
      'Invalid backup file format: Not a valid JSON envelope.'
    );
  }

  return validateParsedBackupEnvelope(parsedEnvelope, options);
}

export function validateParsedBackupEnvelope(
  parsedEnvelope: unknown,
  options: { enforceWebLocalSchemaV3?: boolean } = { enforceWebLocalSchemaV3: true }
): ValidatedBackupEnvelope {
  if (!isPlainObject(parsedEnvelope)) {
    throw new BackupValidationError(
      'invalid_backup_header',
      'Invalid backup envelope: Expected a JSON object.'
    );
  }

  if (isLegacyEncryptedEnvelope(parsedEnvelope)) {
    throw new BackupValidationError(
      'unsupported_encrypted_backup',
      UNSUPPORTED_ENCRYPTED_BACKUP_MESSAGE
    );
  }

  const rawHeader = parsedEnvelope.header;
  if (!isPlainObject(rawHeader)) {
    throw new BackupValidationError(
      'invalid_backup_header',
      'Backup envelope is missing a valid header object.'
    );
  }

  const format = rawHeader.format;
  if (typeof format !== 'string' || format.trim().length === 0) {
    throw new BackupValidationError(
      'invalid_backup_header',
      'Backup header is missing a valid format identifier.'
    );
  }
  if (format !== UNENCRYPTED_BACKUP_FORMAT) {
    throw new BackupValidationError(
      'invalid_backup_header',
      `Unsupported backup format "${format}". Expected "${UNENCRYPTED_BACKUP_FORMAT}".`
    );
  }

  if (!Object.prototype.hasOwnProperty.call(rawHeader, 'format_version')) {
    throw new BackupValidationError(
      'invalid_backup_header',
      'Backup header is missing format_version.'
    );
  }
  const formatVersion = rawHeader.format_version;
  if (typeof formatVersion !== 'number' || !Number.isInteger(formatVersion)) {
    throw new BackupValidationError(
      'invalid_backup_header',
      'Backup header format_version must be an integer.'
    );
  }
  if (formatVersion !== SUPPORTED_BACKUP_FORMAT_VERSION) {
    throw new BackupValidationError(
      'unsupported_format_version',
      `Unsupported backup format_version ${formatVersion}. Expected format_version ${SUPPORTED_BACKUP_FORMAT_VERSION}.`
    );
  }

  if (!Object.prototype.hasOwnProperty.call(rawHeader, 'schema_version')) {
    throw new BackupValidationError(
      'invalid_backup_header',
      'Backup header is missing schema_version.'
    );
  }
  const schemaVersion = rawHeader.schema_version;
  if (typeof schemaVersion !== 'number' || !Number.isInteger(schemaVersion)) {
    throw new BackupValidationError(
      'invalid_snapshot_version',
      'Backup header schema_version must be an integer.'
    );
  }
  if (schemaVersion < 0) {
    throw new BackupValidationError(
      'invalid_snapshot_version',
      `Invalid backup schema_version ${schemaVersion}: cannot be negative.`
    );
  }
  if (options.enforceWebLocalSchemaV3 !== false) {
    if (schemaVersion > SUPPORTED_WEB_LOCAL_BACKUP_VERSION) {
      throw new BackupValidationError(
        'unsupported_future_schema',
        `Unsupported future Web backup schema_version ${schemaVersion}. Web backups support LocalDatabaseState version ${SUPPORTED_WEB_LOCAL_BACKUP_VERSION} only.`
      );
    }
    if (schemaVersion < SUPPORTED_WEB_LOCAL_BACKUP_VERSION) {
      throw new BackupValidationError(
        'invalid_snapshot_version',
        `Unsupported Web backup schema_version ${schemaVersion}. Only LocalDatabaseState version ${SUPPORTED_WEB_LOCAL_BACKUP_VERSION} is supported.`
      );
    }
  }

  if (
    rawHeader.app_version !== undefined &&
    rawHeader.app_version !== null &&
    typeof rawHeader.app_version !== 'string'
  ) {
    throw new BackupValidationError(
      'invalid_backup_header',
      'Backup header app_version must be a string.'
    );
  }

  const rawChecksum = rawHeader.checksum_sha256;
  if (typeof rawChecksum !== 'string' || !SHA256_HEX_REGEX.test(rawChecksum.trim())) {
    throw new BackupValidationError(
      'invalid_backup_header',
      'Backup header checksum_sha256 must be a valid 64-character SHA-256 hex digest.'
    );
  }

  const rawSnapshot = parsedEnvelope.snapshot;
  if (!isPlainObject(rawSnapshot)) {
    throw new BackupValidationError(
      'invalid_payload',
      'Backup envelope is missing a valid snapshot JSON object.'
    );
  }

  const normalizedChecksum = rawChecksum.trim().toLowerCase();
  const envelope: BackupEnvelope = {
    header: {
      format: UNENCRYPTED_BACKUP_FORMAT,
      format_version: SUPPORTED_BACKUP_FORMAT_VERSION,
      app_version:
        typeof rawHeader.app_version === 'string' ? rawHeader.app_version : '1.0.2',
      schema_version: schemaVersion,
      created_at_utc:
        typeof rawHeader.created_at_utc === 'string' ? rawHeader.created_at_utc : '',
      checksum_sha256: normalizedChecksum,
    },
    snapshot: rawSnapshot,
  };

  return {
    envelope,
    snapshot: rawSnapshot,
    checksumSha256: normalizedChecksum,
  };
}

/**
 * Synchronously validates an unencrypted `.daywell` envelope and its canonical SHA-256
 * checksum. Used by synchronous import/preview paths in `SharedStateBridge`.
 */
export function validateUnencryptedEnvelopeSync(
  parsedEnvelope: unknown,
  options: { enforceWebLocalSchemaV3?: boolean } = { enforceWebLocalSchemaV3: false }
): ValidatedBackupEnvelope {
  const validated = validateParsedBackupEnvelope(parsedEnvelope, options);
  const actualChecksum = sha256HexSync(canonicalJsonEncode(validated.snapshot)).toLowerCase();
  if (actualChecksum !== validated.checksumSha256) {
    throw new BackupValidationError(
      'integrity_failure',
      `Integrity check failed: Expected SHA-256 ${validated.checksumSha256.slice(0, 8)}... but got ${actualChecksum.slice(0, 8)}...`
    );
  }
  return validated;
}

/**
 * Serializes a full LocalDatabaseState (v3) directly into an unencrypted `.daywell`
 * backup envelope with a canonical SHA-256 integrity checksum.
 */
export async function createDatabaseBackup(
  state: LocalDatabaseState
): Promise<string> {
  if (
    typeof state.version !== 'number' ||
    !Number.isInteger(state.version) ||
    state.version !== SUPPORTED_WEB_LOCAL_BACKUP_VERSION
  ) {
    throw new BackupValidationError(
      'invalid_snapshot_version',
      `Unsupported LocalDatabaseState version ${String(state.version)}; Web backups require version ${SUPPORTED_WEB_LOCAL_BACKUP_VERSION}.`
    );
  }

  const normalizedSnapshot = JSON.parse(JSON.stringify(state)) as Record<string, unknown>;
  const checksumHex = await computeSha256(canonicalJsonEncode(normalizedSnapshot));

  const envelope: BackupEnvelope = {
    header: {
      format: UNENCRYPTED_BACKUP_FORMAT,
      format_version: SUPPORTED_BACKUP_FORMAT_VERSION,
      app_version: '1.0.2',
      schema_version: state.version,
      created_at_utc: EthiopiaClock.nowUtc().toISOString(),
      checksum_sha256: checksumHex,
    },
    snapshot: normalizedSnapshot,
  };

  return JSON.stringify(envelope, null, 2);
}

/**
 * Reads, verifies, and validates an unencrypted `.daywell` backup envelope fail-closed.
 * Rejects legacy encrypted PBKDF2/AES-GCM envelopes and checksum tampering.
 */
export async function restoreDatabaseBackup(
  envelopeString: string
): Promise<{ state: LocalDatabaseState; checksum: string; header: BackupEnvelopeHeader }> {
  const validated = validateBackupEnvelopeHeader(envelopeString, {
    enforceWebLocalSchemaV3: true,
  });
  const { envelope, snapshot, checksumSha256 } = validated;
  const { header } = envelope;

  const actualChecksum = (await computeSha256(canonicalJsonEncode(snapshot))).toLowerCase();
  if (actualChecksum !== checksumSha256) {
    throw new BackupValidationError(
      'integrity_failure',
      `Integrity check failed: Expected SHA-256 ${checksumSha256.slice(0, 8)}... but got ${actualChecksum.slice(0, 8)}...`
    );
  }

  if (!Object.prototype.hasOwnProperty.call(snapshot, 'version')) {
    throw new BackupValidationError(
      'invalid_snapshot_version',
      'LocalDatabaseState snapshot is missing required version field.'
    );
  }

  const innerVersion = snapshot.version;
  if (typeof innerVersion !== 'number' || !Number.isInteger(innerVersion)) {
    throw new BackupValidationError(
      'invalid_snapshot_version',
      'LocalDatabaseState snapshot version must be an integer.'
    );
  }
  if (innerVersion < 0) {
    throw new BackupValidationError(
      'invalid_snapshot_version',
      `Invalid LocalDatabaseState version ${innerVersion}: cannot be negative.`
    );
  }
  if (innerVersion > SUPPORTED_WEB_LOCAL_BACKUP_VERSION) {
    throw new BackupValidationError(
      'unsupported_future_schema',
      `Unsupported future LocalDatabaseState version ${innerVersion}. Web backups support version ${SUPPORTED_WEB_LOCAL_BACKUP_VERSION} only.`
    );
  }
  if (innerVersion < SUPPORTED_WEB_LOCAL_BACKUP_VERSION) {
    throw new BackupValidationError(
      'invalid_snapshot_version',
      `Unsupported LocalDatabaseState version ${innerVersion}. Only version ${SUPPORTED_WEB_LOCAL_BACKUP_VERSION} is supported.`
    );
  }
  if (innerVersion !== header.schema_version) {
    throw new BackupValidationError(
      'invalid_snapshot_version',
      `Backup header schema_version (${header.schema_version}) does not match snapshot version (${innerVersion}).`
    );
  }

  return {
    state: snapshot as unknown as LocalDatabaseState,
    checksum: actualChecksum,
    header,
  };
}

export function classifyBackupError(error: unknown): {
  kind: BackupFailureKind;
  message: string;
} {
  if (error instanceof BackupValidationError) {
    return { kind: error.kind, message: error.message };
  }
  if (error instanceof Error) {
    return { kind: 'invalid_payload', message: error.message };
  }
  return { kind: 'invalid_payload', message: 'Backup validation failed.' };
}

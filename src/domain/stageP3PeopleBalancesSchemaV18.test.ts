import { describe, it } from 'node:test';
import assert from 'node:assert/strict';
import {
  canonicalJsonEncode,
  computeSha256,
  LEGACY_ENCRYPTED_BACKUP_FORMAT,
  UNENCRYPTED_BACKUP_FORMAT,
} from './backupEnvelope';
import { SharedStateBridge } from '../services/sharedStateBridge';
import { DataPortabilityService } from '../services/dataPortabilityService';
import type {
  Account,
  Debt,
  JournalEntry,
  Party,
  Posting,
  SettlementAllocation,
} from './doubleEntryFinance';

async function withMockBrowserStorage<T>(
  run: (store: Map<string, string>) => T | Promise<T>
): Promise<T> {
  const prevWindow = (globalThis as any).window;
  const prevLocalStorage = (globalThis as any).localStorage;
  const store = new Map<string, string>();
  const mockLocalStorage = {
    getItem: (key: string) => (store.has(key) ? store.get(key)! : null),
    setItem: (key: string, value: string) => {
      store.set(key, String(value));
    },
    removeItem: (key: string) => {
      store.delete(key);
    },
    clear: () => {
      store.clear();
    },
  };

  (globalThis as any).localStorage = mockLocalStorage;
  (globalThis as any).window = {
    localStorage: mockLocalStorage,
    dispatchEvent: () => true,
    CustomEvent: class CustomEvent {
      type: string;
      detail: any;
      constructor(type: string, init?: { detail?: any }) {
        this.type = type;
        this.detail = init?.detail;
      }
    },
  };

  try {
    return await run(store);
  } finally {
    (globalThis as any).window = prevWindow;
    (globalThis as any).localStorage = prevLocalStorage;
  }
}

async function wrapDaywellEnvelope(snapshot: Record<string, unknown>): Promise<string> {
  const checksum = await computeSha256(canonicalJsonEncode(snapshot));
  return JSON.stringify(
    {
      header: {
        format: UNENCRYPTED_BACKUP_FORMAT,
        format_version: 2,
        app_version: '1.0.2+3',
        schema_version: snapshot.schemaVersion ?? 5,
        created_at_utc: '2026-11-22T10:00:00.000Z',
        checksum_sha256: checksum,
      },
      snapshot,
    },
    null,
    2
  );
}

describe('Stage P3: Web Schema v18 People & Balances Portability, Backup & Export', () => {
  it('1. SharedStateBridge exports databaseSchemaVersion 18 and round-trips v18 Party & Debt fields including NULL currencyCode and duplicate party names', async () => {
    await withMockBrowserStorage(async () => {
      const created = '2026-11-20T08:00:00.000Z';
      const updated = '2026-11-21T11:30:00.000Z';

      const snapshotV18: Record<string, unknown> = {
        schemaVersion: 5,
        snapshotFormatVersion: 2,
        databaseSchemaVersion: 18,
        financeSchemaVersion: 7,
        isFinanceSetupCompleted: true,
        openingBalanceCents: 100000,
        accounts: [
          {
            id: 'acc-cash',
            name: 'Cash Wallet',
            type: 'asset',
            subType: 'cash',
            isSystem: false,
            currencyCode: 'ETB',
            isArchived: false,
            openingBalanceCents: 100000,
            openingBalanceDate: '2026-11-01',
            createdAt: created,
          },
        ],
        categories: [
          {
            id: 'cat-other-exp',
            name: 'Other',
            type: 'expense',
            colorHex: '#64748B',
            isDefault: true,
            isArchived: false,
          },
        ],
        parties: [
          {
            id: 'party-dup-1',
            name: 'Abebe',
            partyType: 'person',
            phone: '+251911000001',
            isArchived: false,
            createdAt: created,
            updatedAt: updated,
          },
          {
            id: 'party-dup-2',
            name: 'Abebe',
            partyType: 'merchant',
            notes: 'Wholesale vendor',
            isArchived: false,
            createdAt: created,
            updatedAt: updated,
          },
        ],
        journalEntries: [
          {
            id: 'je-open',
            entryType: 'adjustment',
            description: 'Opening Balance',
            occurrenceDate: '2026-11-01',
            isVoided: false,
            legacySourceTxId: 'open:acc-cash',
            createdAt: created,
          },
          {
            id: 'je-loan-1',
            entryType: 'debt_issuance',
            description: 'Receivable issuance',
            occurrenceDate: '2026-11-20',
            isVoided: false,
            createdAt: created,
          },
          {
            id: 'je-settle-1',
            entryType: 'settlement',
            description: 'Partial settlement',
            occurrenceDate: '2026-11-21',
            isVoided: false,
            createdAt: updated,
          },
          {
            id: 'je-wo-source',
            entryType: 'debt_issuance',
            description: 'Written off receivable',
            occurrenceDate: '2026-11-20',
            isVoided: false,
            createdAt: created,
          },
          {
            id: 'je-wo-entry',
            entryType: 'write_off',
            description: 'Debt Write-Off',
            occurrenceDate: '2026-11-21',
            isVoided: false,
            createdAt: updated,
          },
        ],
        postings: [
          {
            id: 'p-o1',
            entryId: 'je-open',
            accountId: 'acc-cash',
            amountCents: 100000,
            direction: 'debit',
            accountMovementDate: '2026-11-01',
          },
          {
            id: 'p-o2',
            entryId: 'je-open',
            accountId: 'acc-sys-equity',
            amountCents: 100000,
            direction: 'credit',
            accountMovementDate: '2026-11-01',
          },
          {
            id: 'p-l1',
            entryId: 'je-loan-1',
            accountId: 'acc-sys-receivable',
            amountCents: 30000,
            direction: 'debit',
            accountMovementDate: '2026-11-20',
          },
          {
            id: 'p-l2',
            entryId: 'je-loan-1',
            accountId: 'acc-cash',
            amountCents: 30000,
            direction: 'credit',
            accountMovementDate: '2026-11-20',
          },
          {
            id: 'p-s1',
            entryId: 'je-settle-1',
            accountId: 'acc-cash',
            amountCents: 10000,
            direction: 'debit',
            accountMovementDate: '2026-11-21',
          },
          {
            id: 'p-s2',
            entryId: 'je-settle-1',
            accountId: 'acc-sys-receivable',
            amountCents: 10000,
            direction: 'credit',
            accountMovementDate: '2026-11-21',
          },
          {
            id: 'p-w1',
            entryId: 'je-wo-source',
            accountId: 'acc-sys-receivable',
            amountCents: 5000,
            direction: 'debit',
            accountMovementDate: '2026-11-20',
          },
          {
            id: 'p-w2',
            entryId: 'je-wo-source',
            accountId: 'acc-cash',
            amountCents: 5000,
            direction: 'credit',
            accountMovementDate: '2026-11-20',
          },
          {
            id: 'p-we1',
            entryId: 'je-wo-entry',
            accountId: 'acc-sys-expense',
            amountCents: 5000,
            direction: 'debit',
            accountMovementDate: '2026-11-21',
          },
          {
            id: 'p-we2',
            entryId: 'je-wo-entry',
            accountId: 'acc-sys-receivable',
            amountCents: 5000,
            direction: 'credit',
            accountMovementDate: '2026-11-21',
          },
        ],
        debts: [
          {
            id: 'debt-unassigned-null',
            originEntryId: 'je-loan-1',
            partyId: null,
            debtType: 'receivable',
            principalCents: 30000,
            outstandingCents: 20000,
            dueDate: '2026-12-01',
            description: 'Shared bill',
            sourceType: 'sms_split',
            sourceRef: 'sms-102',
            notes: 'Keep unassigned and null currency',
            currencyCode: null,
            status: 'active',
            createdAt: created,
            updatedAt: updated,
          },
          {
            id: 'debt-written-off',
            originEntryId: 'je-wo-source',
            partyId: 'party-dup-2',
            debtType: 'receivable',
            principalCents: 5000,
            outstandingCents: 0,
            description: 'Forgiven',
            currencyCode: 'ETB',
            status: 'written_off',
            writeOffEntryId: 'je-wo-entry',
            createdAt: created,
            updatedAt: updated,
          },
        ],
        settlementAllocations: [
          {
            id: 'alloc-1',
            settlementEntryId: 'je-settle-1',
            debtId: 'debt-unassigned-null',
            allocatedCents: 10000,
            settlementDate: '2026-11-21',
          },
        ],
        transactions: [],
        commitments: [],
        commitmentSettlements: [],
        savingsGoals: [],
        budgets: [],
        recurringRules: [],
      };

      const envelope = await wrapDaywellEnvelope(snapshotV18);
      const firstImport = SharedStateBridge.importFromAndroidJson(envelope);
      assert.strictEqual(firstImport.success, true, firstImport.error);

      // Repeated restore stays idempotent without duplicates or orphans.
      const secondImport = SharedStateBridge.importFromAndroidJson(envelope);
      assert.strictEqual(secondImport.success, true, secondImport.error);

      const exported = JSON.parse(SharedStateBridge.exportToAndroidJson());
      assert.strictEqual(exported.schemaVersion, 5);
      assert.strictEqual(exported.snapshotFormatVersion, 2);
      assert.strictEqual(exported.databaseSchemaVersion, 18);
      assert.strictEqual(exported.parties.length, 2);
      assert.strictEqual(exported.parties[0].partyType, 'person');
      assert.strictEqual(exported.parties[1].partyType, 'merchant');
      assert.strictEqual(exported.parties[1].updatedAt, updated);

      assert.strictEqual(exported.debts.length, 2);
      const unassigned = exported.debts.find(
        (d: any) => d.id === 'debt-unassigned-null'
      );
      assert.strictEqual(unassigned.partyId, undefined);
      assert.strictEqual(unassigned.currencyCode, undefined);
      assert.strictEqual(unassigned.sourceType, 'sms_split');
      assert.strictEqual(unassigned.sourceRef, 'sms-102');
      assert.strictEqual(unassigned.notes, 'Keep unassigned and null currency');
      assert.strictEqual(unassigned.updatedAt, updated);

      const writtenOff = exported.debts.find(
        (d: any) => d.id === 'debt-written-off'
      );
      assert.strictEqual(writtenOff.writeOffEntryId, 'je-wo-entry');
      assert.strictEqual(writtenOff.currencyCode, 'ETB');

      const financeOnlyExport = JSON.parse(
        SharedStateBridge.exportFinanceOnlyJson()
      );
      assert.strictEqual(financeOnlyExport.databaseSchemaVersion, 18);
      assert.strictEqual(financeOnlyExport.debts.length, 2);
      const finOnlyImport = SharedStateBridge.importFinanceOnlyJson(
        JSON.stringify(financeOnlyExport)
      );
      assert.strictEqual(finOnlyImport.success, true, finOnlyImport.error);
    });
  });

  it('2. Valid v17 backups apply safe defaults (partyType=person, updatedAt=createdAt) and NEVER backfill currencyCode to ETB', async () => {
    await withMockBrowserStorage(async () => {
      const v17Created = '2026-10-12T07:45:00.000Z';
      const v17Snapshot: Record<string, unknown> = {
        schemaVersion: 5,
        snapshotFormatVersion: 2,
        databaseSchemaVersion: 17,
        financeSchemaVersion: 7,
        isFinanceSetupCompleted: true,
        openingBalanceCents: 50000,
        accounts: [
          {
            id: 'acc-v17',
            name: 'V17 Bank',
            type: 'asset',
            subType: 'bank',
            isSystem: false,
            currencyCode: 'ETB',
            isArchived: false,
            openingBalanceCents: 50000,
            openingBalanceDate: '2026-10-01',
            createdAt: v17Created,
          },
        ],
        categories: [
          {
            id: 'cat-other-exp',
            name: 'Other',
            type: 'expense',
            colorHex: '#64748B',
            isDefault: true,
            isArchived: false,
          },
        ],
        parties: [
          {
            id: 'party-v17',
            name: 'Dawit',
            phone: '+251911223344',
            isArchived: false,
            createdAt: v17Created,
          },
        ],
        journalEntries: [
          {
            id: 'je-v17-open',
            entryType: 'adjustment',
            description: 'Opening',
            occurrenceDate: '2026-10-01',
            isVoided: false,
            legacySourceTxId: 'open:acc-v17',
            createdAt: v17Created,
          },
          {
            id: 'je-v17-d',
            entryType: 'debt_issuance',
            description: 'Historical loan',
            occurrenceDate: '2026-10-12',
            isVoided: false,
            createdAt: v17Created,
          },
        ],
        postings: [
          {
            id: 'p-v17-o1',
            entryId: 'je-v17-open',
            accountId: 'acc-v17',
            amountCents: 50000,
            direction: 'debit',
            accountMovementDate: '2026-10-01',
          },
          {
            id: 'p-v17-o2',
            entryId: 'je-v17-open',
            accountId: 'acc-sys-equity',
            amountCents: 50000,
            direction: 'credit',
            accountMovementDate: '2026-10-01',
          },
          {
            id: 'p-v17-1',
            entryId: 'je-v17-d',
            accountId: 'acc-sys-receivable',
            amountCents: 14000,
            direction: 'debit',
            accountMovementDate: '2026-10-12',
          },
          {
            id: 'p-v17-2',
            entryId: 'je-v17-d',
            accountId: 'acc-v17',
            amountCents: 14000,
            direction: 'credit',
            accountMovementDate: '2026-10-12',
          },
        ],
        debts: [
          {
            id: 'debt-v17',
            originEntryId: 'je-v17-d',
            partyId: null,
            debtType: 'receivable',
            principalCents: 14000,
            outstandingCents: 14000,
            description: 'Legacy v17 receivable',
            status: 'active',
            createdAt: v17Created,
          },
        ],
        settlementAllocations: [],
        transactions: [],
      };

      const envelope = await wrapDaywellEnvelope(v17Snapshot);
      const res = SharedStateBridge.importFromAndroidJson(envelope);
      assert.strictEqual(res.success, true, res.error);

      const state = SharedStateBridge.assembleLiveDatabaseState();
      assert.strictEqual(state.parties?.length, 1);
      assert.strictEqual(state.parties?.[0].partyType, 'person');
      assert.strictEqual(state.parties?.[0].updatedAt, v17Created);

      assert.strictEqual(state.debts?.length, 1);
      assert.strictEqual(state.debts?.[0].partyId, undefined);
      assert.strictEqual(state.debts?.[0].currencyCode, undefined);
      assert.strictEqual(state.debts?.[0].sourceType, undefined);
      assert.strictEqual(state.debts?.[0].sourceRef, undefined);
      assert.strictEqual(state.debts?.[0].notes, undefined);
      assert.strictEqual(state.debts?.[0].updatedAt, v17Created);
    });
  });

  it('3. Rejects future databaseSchemaVersion 19, invalid currencyCode, tampered checksums & legacy encrypted envelopes fail-closed', async () => {
    await withMockBrowserStorage(async (store) => {
      store.set('daywell_parties', JSON.stringify([{ id: 'keep-p', name: 'Keep' }]));
      const beforeParties = store.get('daywell_parties');

      const baseSnapshot: Record<string, unknown> = {
        schemaVersion: 5,
        snapshotFormatVersion: 2,
        databaseSchemaVersion: 19,
        financeSchemaVersion: 7,
        accounts: [],
        transactions: [],
      };
      const futureEnv = await wrapDaywellEnvelope(baseSnapshot);
      const futureRes = SharedStateBridge.importFromAndroidJson(futureEnv);
      assert.strictEqual(futureRes.success, false);
      assert.strictEqual(futureRes.errorKind, 'unsupported_future_schema');
      assert.strictEqual(store.get('daywell_parties'), beforeParties);

      const invalidCurrencySnapshot: Record<string, unknown> = {
        schemaVersion: 5,
        snapshotFormatVersion: 2,
        databaseSchemaVersion: 18,
        financeSchemaVersion: 7,
        accounts: [],
        transactions: [],
        debts: [
          {
            id: 'bad-debt',
            originEntryId: 'je-missing',
            debtType: 'receivable',
            principalCents: 1000,
            outstandingCents: 1000,
            currencyCode: 'ZZZ',
            status: 'active',
            createdAt: '2026-11-20T00:00:00.000Z',
          },
        ],
      };
      const invalidCcyEnv = await wrapDaywellEnvelope(invalidCurrencySnapshot);
      const invalidCcyRes = SharedStateBridge.importFromAndroidJson(invalidCcyEnv);
      assert.strictEqual(invalidCcyRes.success, false);
      assert.strictEqual(invalidCcyRes.errorKind, 'invalid_payload');
      assert.strictEqual(store.get('daywell_parties'), beforeParties);

      const validEnvObj = JSON.parse(
        await wrapDaywellEnvelope({
          schemaVersion: 5,
          snapshotFormatVersion: 2,
          databaseSchemaVersion: 18,
          accounts: [],
          transactions: [],
        })
      );
      validEnvObj.snapshot.openingBalanceCents = 999999;
      const tamperedRes = SharedStateBridge.importFromAndroidJson(
        JSON.stringify(validEnvObj)
      );
      assert.strictEqual(tamperedRes.success, false);
      assert.strictEqual(tamperedRes.errorKind, 'integrity_failure');

      const legacyEncryptedRes = SharedStateBridge.importFromAndroidJson(
        JSON.stringify({
          header: {
            format: LEGACY_ENCRYPTED_BACKUP_FORMAT,
            kdf: 'PBKDF2-HMAC-SHA256',
          },
          ciphertext_base64: 'AAAA',
        })
      );
      assert.strictEqual(legacyEncryptedRes.success, false);
      assert.strictEqual(
        legacyEncryptedRes.errorKind,
        'unsupported_encrypted_backup'
      );
      assert.strictEqual(store.get('daywell_parties'), beforeParties);
    });
  });

  it('4. DataPortabilityService CSV & SQLite analytical script preserve v18 columns, idx_settlement_allocations_debt_id and NULL historical currencyCode', () => {
    const created = '2026-11-20T08:00:00.000Z';
    const parties: Party[] = [
      {
        id: 'p-1',
        name: 'Kassa',
        partyType: 'merchant',
        phone: '+251944556677',
        notes: 'Tea supplier',
        isArchived: false,
        createdAt: created,
      },
    ];
    const accounts: Account[] = [
      {
        id: 'acc-sys-receivable',
        name: 'Receivable Control',
        type: 'asset',
        subType: 'receivable',
        isSystem: true,
        currencyCode: 'ETB',
        isArchived: false,
        openingBalanceCents: 0,
        openingBalanceDate: '2026-11-01',
        createdAt: created,
      },
      {
        id: 'acc-cash',
        name: 'Cash',
        type: 'asset',
        subType: 'cash',
        isSystem: false,
        currencyCode: 'ETB',
        isArchived: false,
        openingBalanceCents: 0,
        openingBalanceDate: '2026-11-01',
        createdAt: created,
      },
    ];
    const entries: JournalEntry[] = [
      {
        id: 'je-1',
        entryType: 'debt_issuance',
        description: 'Claim',
        occurrenceDate: '2026-11-20',
        isVoided: false,
        createdAt: created,
      },
    ];
    const postings: Posting[] = [
      {
        id: 'p1',
        entryId: 'je-1',
        accountId: 'acc-sys-receivable',
        amountCents: 9500,
        direction: 'debit',
        accountMovementDate: '2026-11-20',
      },
      {
        id: 'p2',
        entryId: 'je-1',
        accountId: 'acc-cash',
        amountCents: 9500,
        direction: 'credit',
        accountMovementDate: '2026-11-20',
      },
    ];
    const debts: Debt[] = [
      {
        id: 'd-unassigned',
        originEntryId: 'je-1',
        partyId: undefined,
        debtType: 'receivable',
        principalCents: 9500,
        outstandingCents: 9500,
        description: 'Unassigned item',
        sourceType: 'manual_entry',
        sourceRef: 'ref-42',
        notes: 'Historical null currency',
        currencyCode: undefined,
        status: 'active',
        createdAt: created,
      },
    ];
    const allocations: SettlementAllocation[] = [];

    const partiesCsv = DataPortabilityService.exportPartiesCsv(parties);
    assert.ok(
      partiesCsv.includes(
        '"id","name","partyType","phone","notes","isArchived","createdAt","updatedAt"'
      )
    );
    assert.ok(partiesCsv.includes('"merchant"'));

    const debtsCsv = DataPortabilityService.exportDebtsCsv({
      accounts,
      entries,
      postings,
      debts,
      allocations,
    });
    assert.ok(
      debtsCsv.includes(
        '"dueDate","description","sourceType","sourceRef","notes","recordedCurrencyCode","status","writeOffEntryId","createdAt","updatedAt"'
      )
    );
    assert.ok(
      debtsCsv.includes(
        '"manual_entry","ref-42","Historical null currency","","active"'
      )
    );

    const sql = DataPortabilityService.generateSqliteAnalyticalScript({
      accounts,
      parties,
      entries,
      postings,
      debts,
      settlementAllocations: allocations,
      categories: [],
      reservedSavingsCents: 0,
    });
    assert.ok(sql.includes("party_type TEXT NOT NULL DEFAULT 'person'"));
    assert.ok(sql.includes('updated_at TEXT'));
    assert.ok(sql.includes('source_type TEXT,'));
    assert.ok(sql.includes('source_ref TEXT,'));
    assert.ok(sql.includes('currency_code TEXT,'));
    assert.ok(
      sql.includes(
        'CREATE INDEX IF NOT EXISTS idx_settlement_allocations_debt_id ON settlement_allocations(debt_id);'
      )
    );
    assert.ok(
      sql.includes(
        "INSERT INTO debts (id, origin_entry_id, party_id, debt_type, principal_cents, outstanding_cents, due_date, description, source_type, source_ref, notes, currency_code, status, write_off_entry_id, created_at, updated_at) VALUES ('d-unassigned', 'je-1', NULL, 'receivable', 9500, 9500, NULL, 'Unassigned item', 'manual_entry', 'ref-42', 'Historical null currency', NULL, 'active', NULL, '2026-11-20T08:00:00.000Z', '2026-11-20T08:00:00.000Z');"
      )
    );
  });
});

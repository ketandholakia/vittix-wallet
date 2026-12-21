import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vittix_wallet/core/database/app_database.dart'
    hide isNull, isNotNull;
import 'package:vittix_wallet/core/database/database_provider.dart';
import 'package:vittix_wallet/features/settings/presentation/settings_providers.dart';
import 'package:vittix_wallet/features/sync/data/sync_service.dart';
import 'package:vittix_wallet/features/users/presentation/active_actor_provider.dart';

class _FakeSecureStorage extends FlutterSecureStorage {
  // Mutable on purpose: the notifiers' update methods write through.
  _FakeSecureStorage(Map<String, String> values) : _values = values;
  final Map<String, String> _values;

  @override
  Future<String?> read({
    required String key,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async => _values[key];

  @override
  Future<void> write({
    required String key,
    required String? value,
    AppleOptions? iOptions,
    AndroidOptions? aOptions,
    LinuxOptions? lOptions,
    WebOptions? webOptions,
    AppleOptions? mOptions,
    WindowsOptions? wOptions,
  }) async {
    if (value != null) _values[key] = value;
  }
}

/// The Nextcloud transport is a full round trip: download the per-wallet
/// state file, merge, upload the merged state, then apply the response.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const walletUuid = 'W-cloud-uuid';
  const baseUrl = 'https://cloud.example.com/dav/vittix';

  late AppDatabase db;
  late ProviderContainer container;
  late String capturedUrl;
  String? uploadedBody;
  String? uploadedContentType;
  var getUrlCount = 0;
  var failPut = false;
  http.Response Function(http.Request request)? onGet;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    uploadedBody = null;
    uploadedContentType = null;
    getUrlCount = 0;
    failPut = false;
    onGet = null;
    capturedUrl = '';
    db = AppDatabase.forTesting(NativeDatabase.memory());

    final walletId = await db
        .into(db.wallets)
        .insert(
          WalletsCompanion.insert(
            name: 'Cloud Wallet',
            uuid: const Value(walletUuid),
          ),
        );
    final accountId = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            walletId: Value(walletId),
            name: 'Cloud Account',
            type: AccountType.bank,
            icon: 0,
            color: '000000',
          ),
        );
    final categoryId = await db
        .into(db.categories)
        .insert(
          const CategoriesCompanion(
            name: Value('Food'),
            icon: Value(1),
            color: Value('FFFFFF'),
          ),
        );
    await db
        .into(db.walletMembers)
        .insert(
          WalletMembersCompanion.insert(
            walletId: walletId,
            accountId: accountId,
            role: WalletRole.owner,
          ),
        );
    await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            walletId: Value(walletId),
            uuid: const Value('tx-cloud-1'),
            amount: 100.0,
            date: DateTime(2026, 12, 1),
            type: TransactionType.expense,
            categoryId: categoryId,
            accountId: accountId,
            note: const Value('local'),
            updatedAt: Value(DateTime(2026, 12, 1, 10)),
            createdAt: Value(DateTime(2026, 12, 1, 10)),
          ),
        );

    final mockClient = MockClient((request) async {
      capturedUrl = request.url.toString();
      if (request.method == 'GET') {
        getUrlCount++;
        if (onGet == null) return http.Response('Not Found', 404);
        return onGet!(request);
      }
      if (request.method == 'PUT') {
        if (failPut) return http.Response('Internal Error', 500);
        uploadedBody = utf8.decode(request.bodyBytes);
        uploadedContentType = request.headers['Content-Type'];
        return http.Response('', 204);
      }
      fail('Unexpected HTTP method ${request.method}');
    });

    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        activeActorProvider.overrideWith((ref) async* {
          final members = await db.walletDao.getMembersForWallet(walletId);
          yield members.first;
        }),
        isSimulatedSyncProvider.overrideWith(
          (ref) => IsSimulatedSyncNotifier(null),
        ),
        syncUrlProvider.overrideWith(
          (ref) => SyncUrlNotifier(null)..updateSyncUrl(baseUrl),
        ),
        nextcloudUsernameProvider.overrideWith(
          (ref) => NextcloudUsernameNotifier(
            _FakeSecureStorage({'nextcloudUsername': 'user'}),
          ),
        ),
        nextcloudPasswordProvider.overrideWith(
          (ref) => NextcloudPasswordNotifier(
            _FakeSecureStorage({'nextcloudPassword': 'pass'}),
          ),
        ),
        syncStateProvider.overrideWith(
          (ref) => SyncNotifier(
            ref,
            ref.watch(databaseProvider),
            httpClient: mockClient,
          ),
        ),
      ],
    );
    await container.read(activeActorProvider.future);
    // Force-build the credential notifiers and set their state synchronously:
    // their async secure-storage load would otherwise still be pending when
    // performSync reads them.
    await container
        .read(nextcloudUsernameProvider.notifier)
        .updateUsername('user');
    await container
        .read(nextcloudPasswordProvider.notifier)
        .updatePassword('pass');
  });

  tearDown(() async {
    await db.close();
    container.dispose();
  });

  test('first sync creates and uploads the per-wallet state file', () async {
    await container.read(syncStateProvider.notifier).performSync();
    expect(container.read(syncStateProvider).status, SyncStatus.success);
    // Exactly one download: the state file was fetched before the upload.
    expect(getUrlCount, 1);

    // The state file is named by the wallet uuid, so wallets never share
    // state.
    expect(capturedUrl, '$baseUrl/vittix_sync_$walletUuid.json');
    expect(uploadedBody, isNotNull);
    expect(uploadedContentType, 'application/json');
    final uploaded = jsonDecode(uploadedBody!) as Map<String, dynamic>;
    final wallets = uploaded['wallets'] as List<dynamic>;
    expect(
      wallets.any((w) => (w as Map<String, dynamic>)['uuid'] == walletUuid),
      isTrue,
    );
  });

  test(
    'second sync merges a newer remote transaction and uploads the merged state',
    () async {
      // Prime the state file the way a first sync on this device would.
      await container.read(syncStateProvider.notifier).performSync();
      expect(uploadedBody, isNotNull);
      final serverState = jsonDecode(uploadedBody!) as Map<String, dynamic>;

      final accountUuid = (await db.select(db.accounts).get()).first.uuid;
      final categoryUuid = (await db.select(db.categories).get()).first.uuid;

      // Another device edits the same transaction, newer than anything this
      // device has seen (but within the clock-skew guard).
      final remoteEditedAt = DateTime.now().add(const Duration(seconds: 30));
      final txs = serverState['transactions'] as List<dynamic>;
      for (final tx in txs) {
        final row = tx as Map<String, dynamic>;
        if (row['uuid'] == 'tx-cloud-1') {
          row['amount'] = 777.0;
          row['note'] = 'remote edit';
          row['updatedAt'] = remoteEditedAt.millisecondsSinceEpoch;
          row['categoryUuid'] = categoryUuid;
          row['accountUuid'] = accountUuid;
        }
      }
      final patched = jsonEncode(serverState);
      onGet = (request) => http.Response(patched, 200);

      await container.read(syncStateProvider.notifier).performSync();
      expect(container.read(syncStateProvider).status, SyncStatus.success);

      // The remote edit was applied locally.
      final updated = await (db.select(
        db.transactions,
      )..where((t) => t.uuid.equals('tx-cloud-1'))).getSingle();
      expect(updated.amount, 777.0);
      expect(updated.note, 'remote edit');

      // The merged state was uploaded again.
      expect(uploadedBody, isNotNull);
      final uploaded = jsonDecode(uploadedBody!) as Map<String, dynamic>;
      final uploadedTxs = uploaded['transactions'] as List<dynamic>;
      final uploadedRow = uploadedTxs
          .map((t) => t as Map<String, dynamic>)
          .firstWhere((t) => t['uuid'] == 'tx-cloud-1');
      expect(uploadedRow['amount'], 777.0);
      expect(uploadedRow['note'], 'remote edit');
    },
  );

  test(
    'a failed upload reports an error and leaves the local database untouched',
    () async {
      failPut = true;
      await expectLater(
        container.read(syncStateProvider.notifier).performSync(),
        throwsA(isA<Exception>()),
      );
      expect(container.read(syncStateProvider).status, SyncStatus.error);
      // Upload happens before the local apply: nothing was written.
      final txs = await db.select(db.transactions).get();
      expect(txs, hasLength(1));
      expect((txs.single).note, 'local');
    },
  );
}

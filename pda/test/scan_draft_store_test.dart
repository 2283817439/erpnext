import 'package:flutter_test/flutter_test.dart';
import 'package:panhub_pda/services/scan_draft_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('未确认扫码清单重启后可恢复数量和查询详情', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await ScanDraftStore.load();
    await store.save([
      const ScanDraftEntry(
        clientRef: 'pda-stable-ref',
        code: 'BATCH-001',
        scanCount: 3,
        qty: 2.5,
        lookupSource: 'pda_lookup',
        lookupData: {
          'code_type': 'batch',
          'item_code': 'ITEM-001',
          'item_name': '测试物料',
        },
      ),
    ]);

    final restored = await ScanDraftStore.load();
    final entries = restored.list();

    expect(restored.loadError, isNull);
    expect(entries, hasLength(1));
    expect(entries.single.clientRef, 'pda-stable-ref');
    expect(entries.single.code, 'BATCH-001');
    expect(entries.single.scanCount, 3);
    expect(entries.single.qty, 2.5);
    expect(entries.single.lookupSource, 'pda_lookup');
    expect(entries.single.lookupData['item_code'], 'ITEM-001');
  });

  test('损坏草稿会报错并保留原始数据，拒绝静默覆盖', () async {
    SharedPreferences.setMockInitialValues({
      'pda_scan_draft_v1': '{broken-json',
    });
    final store = await ScanDraftStore.load();

    expect(store.list(), isEmpty);
    expect(store.loadError, contains('无法读取本地扫码草稿'));
    await expectLater(store.save([]), throwsA(isA<StateError>()));

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('pda_scan_draft_v1'), '{broken-json');
  });
}

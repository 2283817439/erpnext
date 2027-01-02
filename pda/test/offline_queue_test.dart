import 'package:flutter_test/flutter_test.dart';
import 'package:panhub_pda/config/app_config.dart';
import 'package:panhub_pda/services/offline_queue.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('client_ref 唯一且带 pda- 前缀', () {
    final refs = List.generate(200, (_) => OfflineQueue.newClientRef());
    expect(refs.toSet().length, 200);
    expect(refs.every((r) => r.startsWith('pda-')), isTrue);
  });

  test('离线队列入队后可持久化读回，client_ref 不变', () async {
    SharedPreferences.setMockInitialValues({});
    final queue = await OfflineQueue.load();
    final op = await queue.enqueue('scan_confirm', {'code': 'ABC123'});

    final reloaded = await OfflineQueue.load();
    final items = reloaded.list();
    expect(items.length, 1);
    expect(items.single.clientRef, op.clientRef);
    expect(items.single.toRequest()['client_ref'], op.clientRef);
    expect(items.single.payload['code'], 'ABC123');
  });

  test('扫码草稿重试入队复用 client_ref，不产生重复操作', () async {
    SharedPreferences.setMockInitialValues({});
    final queue = await OfflineQueue.load();

    await queue.enqueue(
      'scan_confirm',
      {'code': 'ABC123', 'scan_count': 2},
      clientRef: 'pda-stable-ref',
    );
    await queue.enqueue(
      'scan_confirm',
      {'code': 'ABC123', 'scan_count': 2},
      clientRef: 'pda-stable-ref',
    );

    final items = queue.list();
    expect(items, hasLength(1));
    expect(items.single.clientRef, 'pda-stable-ref');
    expect(items.single.payload['scan_count'], 2);
  });

  test('服务器地址规范化', () {
    expect(AppConfig.normalizeServerUrl('192.168.1.10:8105/'),
        'http://192.168.1.10:8105');
    expect(AppConfig.normalizeServerUrl('https://example.com/'),
        'https://example.com');
  });
}

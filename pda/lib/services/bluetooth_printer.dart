import 'dart:convert';

import 'package:flutter/services.dart';

/// 已配对的蓝牙设备（原生层返回）。
class BondedDevice {
  const BondedDevice({required this.name, required this.address});

  final String name;
  final String address;

  factory BondedDevice.fromMap(Map<dynamic, dynamic> map) {
    return BondedDevice(
      name: '${map['name'] ?? ''}',
      address: '${map['address'] ?? ''}',
    );
  }
}

/// 蓝牙标签打印：把服务端标签原始指令（base64）解码成字节后写入打印机。
///
/// 原生实现见 android/.../MainActivity.kt 的 MethodChannel
/// `com.panhub.pda/bluetooth`：
/// - SPP：经典蓝牙 RFCOMM（UUID 00001101-0000-1000-8000-00805F9B34FB）；
/// - BLE：GATT 连接后找第一个可写特征分片写入。
/// 不引第三方蓝牙插件，避免插件与新版 Flutter/Android 权限模型脱节。
///
/// TODO(真机未验): SPP/BLE 出纸、MTU 分片、不同标签机指令集
/// （ESC/POS / TSPL / ZPL）均未在真机验证，见 README 未验项。
class BluetoothPrinter {
  static const _channel = MethodChannel('com.panhub.pda/bluetooth');

  /// 列出已配对设备（须先在系统蓝牙里配对标签机；本壳不做扫描配对，
  /// TODO 需要时再加 BLE scan + 配对流程）。
  Future<List<BondedDevice>> bondedDevices() async {
    final result =
        await _channel.invokeListMethod<dynamic>('bondedDevices');
    return (result ?? [])
        .whereType<Map>()
        .map(BondedDevice.fromMap)
        .toList();
  }

  /// 发送原始字节。[mode] 为 'spp' 或 'ble'。
  Future<void> sendRaw({
    required String address,
    required String mode,
    required List<int> bytes,
  }) async {
    await _channel.invokeMethod<void>('sendRaw', {
      'address': address,
      'mode': mode,
      'bytes': Uint8List.fromList(bytes),
    });
  }

  /// 服务端标签指令入口：base64 解码后原样写入，不做任何本地改写。
  Future<void> printLabelBase64({
    required String address,
    required String mode,
    required String rawBase64,
  }) async {
    final bytes = base64Decode(rawBase64);
    if (bytes.isEmpty) {
      throw const FormatException('标签原始指令为空');
    }
    await sendRaw(address: address, mode: mode, bytes: bytes);
  }
}

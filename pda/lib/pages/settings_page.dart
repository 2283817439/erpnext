import 'package:flutter/material.dart';

import '../config/app_config.dart';
import '../services/bluetooth_printer.dart';
import '../services/erpnext_client.dart';

/// 设置页：服务器地址、连通性自检（ping）、蓝牙标签机选择。
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.config});

  final AppConfig config;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  final _serverCtrl = TextEditingController();
  final _printerCtrl = TextEditingController();
  String _mode = 'spp';
  String? _status;
  List<BondedDevice> _devices = [];

  @override
  void initState() {
    super.initState();
    _serverCtrl.text = widget.config.serverUrl;
    _printerCtrl.text = widget.config.printerAddress;
    _mode = widget.config.printerMode;
  }

  @override
  void dispose() {
    _serverCtrl.dispose();
    _printerCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    await widget.config.setServerUrl(_serverCtrl.text);
    await widget.config.savePrinter(_printerCtrl.text, _mode);
    if (mounted) setState(() => _status = '已保存');
  }

  Future<void> _ping() async {
    await _save();
    setState(() => _status = '自检中…');
    try {
      final result = await ErpNextClient(widget.config).ping();
      if (mounted) setState(() => _status = 'ping 成功：$result');
    } catch (e) {
      if (mounted) setState(() => _status = 'ping 失败：$e');
    }
  }

  Future<void> _loadDevices() async {
    try {
      final devices = await BluetoothPrinter().bondedDevices();
      if (!mounted) return;
      setState(() {
        _devices = devices;
        _status = devices.isEmpty
            ? '无已配对蓝牙设备：先在系统蓝牙里配对标签机（真机未验）'
            : '已配对 ${devices.length} 台，点选设为标签机';
      });
    } catch (e) {
      if (mounted) setState(() => _status = '读取蓝牙设备失败：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _serverCtrl,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: '服务器地址',
              hintText: 'http://192.168.1.10:8105',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _printerCtrl,
            decoration: const InputDecoration(
              labelText: '蓝牙标签机 MAC 地址',
              hintText: 'AA:BB:CC:DD:EE:FF',
            ),
          ),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'spp', label: Text('SPP 经典蓝牙')),
              ButtonSegment(value: 'ble', label: Text('BLE')),
            ],
            selected: {_mode},
            onSelectionChanged: (s) => setState(() => _mode = s.first),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            children: [
              FilledButton(onPressed: _save, child: const Text('保存')),
              OutlinedButton(onPressed: _ping, child: const Text('连通性自检')),
              OutlinedButton(
                  onPressed: _loadDevices, child: const Text('已配对蓝牙设备')),
            ],
          ),
          if (_status != null) ...[
            const SizedBox(height: 16),
            SelectableText(_status!),
          ],
          for (final d in _devices)
            ListTile(
              title: Text(d.name.isEmpty ? '(无名称)' : d.name),
              subtitle: Text(d.address),
              onTap: () => setState(() => _printerCtrl.text = d.address),
            ),
        ],
      ),
    );
  }
}

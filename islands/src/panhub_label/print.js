// 磐枢仓储 · 标签三路打印前端发送（从零新写）
// 网口：服务端直发（label_api.print_network），前端不参与。
// USB：QZ Tray（本机代理）发原始指令；未装 QZ 时浏览器打印预览 HTML 兜底。
// 蓝牙：Web Bluetooth 仅支持 BLE GATT；iOS Safari 不支持 Web Bluetooth，
//       经典蓝牙 SPP 打印机浏览器也连不上——这两类靠 PDA 安卓壳原生蓝牙补（未验）。

export function base64ToBytes(b64) {
	const bin = atob(b64);
	const bytes = new Uint8Array(bin.length);
	for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
	return bytes;
}

export async function printViaQzTray(printerName, rawBase64) {
	// QZ Tray 引导：需本机安装 QZ Tray 并信任本站证书；未装时抛错由上层提示下载/兜底。
	if (!window.qz) {
		throw new Error(
			"未检测到 QZ Tray：请在本机安装 QZ Tray（qz.io）并保持运行，或改用浏览器打印兜底"
		);
	}
	if (!window.qz.websocket.isActive()) {
		await window.qz.websocket.connect();
	}
	const config = window.qz.configs.create(printerName || null);
	await window.qz.print(config, [
		{ type: "raw", format: "base64", flavor: "base64", data: rawBase64 },
	]);
}

export function printViaBrowser(previewHtml) {
	// 兜底：新窗口打开服务端预览 HTML 走浏览器打印（尺寸/走纸需人工核对）。
	const win = window.open("", "_blank");
	if (!win) throw new Error("浏览器拦截了打印窗口，请允许弹窗后重试");
	win.document.write(
		`<!DOCTYPE html><html><head><meta charset="utf-8"><title>标签打印</title></head>` +
			`<body>${previewHtml}<script>window.onload=()=>window.print()<\/script></body></html>`
	);
	win.document.close();
}

export async function printViaBluetoothBle(bluetoothName, rawBase64) {
	if (!navigator.bluetooth) {
		throw new Error(
			"当前浏览器不支持 Web Bluetooth（iOS 不支持）：请改用安卓 Chrome/PDA 壳，或 USB/网口打印"
		);
	}
	// BLE 标签机常见服务/特征（各厂商不同，真机须按型号校准 UUID——未验项）
	const SERVICE_UUIDS = [
		"0000ffe0-0000-1000-8000-00805f9b34fb",
		"000018f0-0000-1000-8000-00805f9b34fb",
		"49535343-fe7d-4ae5-8fa9-9fafd205e455",
	];
	const device = await navigator.bluetooth.requestDevice({
		filters: bluetoothName ? [{ namePrefix: bluetoothName }] : undefined,
		acceptAllDevices: !bluetoothName,
		optionalServices: SERVICE_UUIDS,
	});
	const server = await device.gatt.connect();
	let characteristic = null;
	for (const uuid of SERVICE_UUIDS) {
		try {
			const service = await server.getPrimaryService(uuid);
			const chars = await service.getCharacteristics();
			characteristic = chars.find((c) => c.properties.write || c.properties.writeWithoutResponse);
			if (characteristic) break;
		} catch (e) {
			/* 该服务不存在，继续试下一个 */
		}
	}
	if (!characteristic) {
		throw new Error("未找到可写 BLE 特征：该打印机可能是经典蓝牙 SPP，浏览器连不上，请用 PDA 壳");
	}
	const bytes = base64ToBytes(rawBase64);
	const CHUNK = 180; // BLE 单包上限保守值
	for (let i = 0; i < bytes.length; i += CHUNK) {
		const chunk = bytes.slice(i, i + CHUNK);
		if (characteristic.properties.writeWithoutResponse) {
			await characteristic.writeValueWithoutResponse(chunk);
		} else {
			await characteristic.writeValue(chunk);
		}
	}
}

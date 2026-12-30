<template>
	<div class="panhub-label">
		<h3>条码标签打印</h3>
		<!-- 联动分步：做完上一步才显示下一步，字段自动带入 -->
		<ol class="steps">
			<li :class="{ active: step === 1 }">1 选物料/批次/库位</li>
			<li :class="{ active: step === 2 }">2 预览</li>
			<li :class="{ active: step === 3 }">3 选打印机</li>
			<li :class="{ active: step === 4 }">4 打印</li>
		</ol>
		<div v-if="error" class="alert alert-danger">{{ error }}</div>
		<div v-if="notice" class="alert alert-success">{{ notice }}</div>
		<div class="alert alert-info" :class="{ 'scan-flash': scanFlash }">
			扫码枪就绪：按扫码枪扳机或 PDA 物理扫描键即可扫码（不用点相机），
			扫到物料/批次/库位自动填入第一步。
			<label class="scan-threshold">
				识别间隔阈值(ms)
				<input v-model.number="scanThreshold" type="number" min="10" max="200" @change="onThreshold" />
			</label>
			<button class="btn btn-default btn-xs" disabled title="相机扫码为次级入口，本页未接入；请用扫码枪/PDA 物理键">
				相机扫码（次级，未接入）
			</button>
		</div>

		<!-- 第一步 -->
		<section v-if="step === 1">
			<label>物料类型（联动默认尺寸）</label>
			<select v-model="form.material_type" class="form-control" @change="onMaterialType">
				<option v-for="t in materialTypes" :key="t" :value="t">{{ t }}</option>
			</select>
			<label>物料（搜编码/品名，选中自动带入品名与批次）</label>
			<input v-model="itemQuery" class="form-control" placeholder="输入后搜索" @input="searchItems" />
			<ul class="list-group">
				<li v-for="it in items" :key="it.item_code" class="list-group-item" @click="pickItem(it)">
					{{ it.item_code }} · {{ it.item_name }}
				</li>
			</ul>
			<p v-if="form.item_code">已选：{{ form.item_code }} {{ form.item_name }}</p>
			<label>批次（随物料联动）</label>
			<select v-model="form.batch_no" class="form-control">
				<option value="">（无批次）</option>
				<option v-for="b in batches" :key="b.batch_no" :value="b.batch_no">{{ b.batch_no }}</option>
			</select>
			<label>库位</label>
			<input v-model="warehouseQuery" class="form-control" placeholder="输入后搜索" @input="searchWarehouses" />
			<ul class="list-group">
				<li v-for="w in warehouses" :key="w.name" class="list-group-item" @click="form.warehouse = w.name">
					{{ w.name }}
				</li>
			</ul>
			<p v-if="form.warehouse">已选库位：{{ form.warehouse }}</p>
			<label>数量</label>
			<input v-model.number="form.qty" type="number" class="form-control" />
			<label>单位</label>
			<select v-model="form.uom" class="form-control">
				<option v-for="u in ['公斤', '箱', '袋', '件', '个', '桶', '托']" :key="u">{{ u }}</option>
			</select>
			<label>标签尺寸（已按物料类型联动，可改）</label>
			<select v-model="form.label_size" class="form-control">
				<option v-for="(s, k) in sizes" :key="k" :value="k">{{ s.label }}</option>
			</select>
			<button class="btn btn-primary" :disabled="!form.item_code" @click="goPreview">下一步：预览</button>
		</section>

		<!-- 第二步 -->
		<section v-if="step === 2">
			<div v-html="previewHtml"></div>
			<Barcode128
				v-if="label && label.barcode"
				ref="barcodeRef"
				:content="label.barcode"
				format="CODE128"
				@error="onCodeError"
			/>
			<QrCode
				v-if="label && label.qr"
				ref="qrRef"
				:text="label.qr"
				error-correction-level="Q"
				@error="onCodeError"
			/>
			<div>
				<button v-if="label && label.barcode" class="btn btn-default" @click="downloadBarcode">
					下载一维码 PNG
				</button>
				<button v-if="label && label.qr" class="btn btn-default" @click="downloadQr">
					下载二维码 PNG
				</button>
			</div>
			<button class="btn btn-default" @click="step = 1">上一步</button>
			<button class="btn btn-primary" @click="goPrinters">下一步：选打印机</button>
		</section>

		<!-- 第三步 -->
		<section v-if="step === 3">
			<p v-if="!printers.length" class="alert alert-warning">
				没有启用的打印机档案，请先在 Desk 建「Panhub Printer」。
			</p>
			<label v-for="p in printers" :key="p.name" class="printer-option">
				<input v-model="printerName" type="radio" :value="p.name" />
				{{ p.printer_name }}（{{ p.connection_type }} · {{ p.command_set }} · 默认 {{ p.default_label_size }}）
				<span v-if="p.is_default">· 默认</span>
			</label>
			<label>份数</label>
			<input v-model.number="copies" type="number" min="1" class="form-control" />
			<p class="text-muted">
				蓝牙仅 BLE（iOS/经典 SPP 不支持，靠 PDA 壳）；USB 走 QZ Tray，未装可浏览器打印兜底；网口服务端直发。
			</p>
			<button class="btn btn-default" @click="step = 2">上一步</button>
			<button class="btn btn-primary" :disabled="!printerName" @click="step = 4">下一步：打印</button>
		</section>

		<!-- 第四步 -->
		<section v-if="step === 4">
			<p>打印机：{{ printerName }} · 份数：{{ copies }} · 尺寸：{{ form.label_size }}</p>
			<button class="btn btn-primary" :disabled="printing" @click="doPrint">
				{{ printing ? "打印中…" : "打印" }}
			</button>
			<button class="btn btn-default" :disabled="printing" @click="browserFallback">浏览器打印兜底</button>
			<button class="btn btn-default" @click="step = 3">上一步</button>
			<button class="btn btn-default" @click="restart">再打一张（回第一步）</button>
		</section>
	</div>
</template>

<script setup>
import { onBeforeUnmount, onMounted, ref } from "vue";
import Barcode128 from "./Barcode128.vue";
import QrCode from "./QrCode.vue";
import { printViaBluetoothBle, printViaBrowser, printViaQzTray } from "./print.js";
import { attachScanWedge, beep } from "../shared/scan_wedge.js";

const API = "erpnext.panhub_warehouse.label_api.";
const step = ref(1);
const error = ref("");
const notice = ref("");
const printing = ref(false);
const sizes = ref({});
const materialTypes = ref([]);
const settings = ref({});
const items = ref([]);
const batches = ref([]);
const warehouses = ref([]);
const printers = ref([]);
const itemQuery = ref("");
const warehouseQuery = ref("");
const previewHtml = ref("");
const label = ref(null);
const barcodeRef = ref(null);
const qrRef = ref(null);

function onCodeError(e) {
	error.value = `条码预览异常：${(e && e.message) || e}`;
}

async function downloadBarcode() {
	try {
		await barcodeRef.value.downloadPng();
	} catch (e) {
		onCodeError(e);
	}
}

async function downloadQr() {
	try {
		await qrRef.value.downloadPng();
	} catch (e) {
		onCodeError(e);
	}
}
const printerName = ref("");
const copies = ref(1);
const form = ref({
	material_type: "成品",
	item_code: "",
	item_name: "",
	batch_no: "",
	warehouse: "",
	qty: null,
	uom: "公斤",
	label_size: "100x60",
});

async function call(method, args = {}) {
	if (window.frappe && window.frappe.call) {
		const r = await window.frappe.call(API + method, args);
		return r.message;
	}
	const res = await fetch("/api/method/" + API + method, {
		method: "POST",
		headers: { "Content-Type": "application/json", Accept: "application/json" },
		body: JSON.stringify(args),
	});
	if (!res.ok) throw new Error(`HTTP ${res.status}`);
	return (await res.json()).message;
}

function sizeForMaterial(type) {
	const field = {
		成品: "size_finished", 原料: "size_raw", 辅料: "size_auxiliary",
		内包材: "size_inner_pack", 外包材: "size_outer_pack",
	}[type];
	return (field && settings.value[field]) || "60x40";
}

function onMaterialType() {
	form.value.label_size = sizeForMaterial(form.value.material_type);
}

async function searchItems() {
	if (!itemQuery.value) return (items.value = []);
	items.value = await call("search_items", { txt: itemQuery.value });
}

async function pickItem(it) {
	form.value.item_code = it.item_code;
	form.value.item_name = it.item_name;
	if (it.stock_uom) form.value.uom = it.stock_uom;
	items.value = [];
	batches.value = await call("search_batches", { item_code: it.item_code });
	form.value.batch_no = batches.value.length ? batches.value[0].batch_no : "";
}

async function searchWarehouses() {
	if (!warehouseQuery.value) return (warehouses.value = []);
	warehouses.value = await call("search_warehouses", { txt: warehouseQuery.value });
}

async function goPreview() {
	error.value = "";
	try {
		const r = await call("preview", { payload: form.value });
		label.value = r.label;
		previewHtml.value = r.html;
		step.value = 2;
	} catch (e) {
		error.value = `预览失败：${e.message || e}`;
	}
}

async function goPrinters() {
	error.value = "";
	try {
		printers.value = await call("list_printers", { only_enabled: 1 });
		const def = printers.value.find((p) => p.is_default) || printers.value[0];
		if (def) printerName.value = def.name;
		copies.value = settings.value.default_copies || 1;
		step.value = 3;
	} catch (e) {
		error.value = `加载打印机失败：${e.message || e}`;
	}
}

async function doPrint() {
	error.value = "";
	notice.value = "";
	printing.value = true;
	const printer = printers.value.find((p) => p.name === printerName.value);
	try {
		if (printer.connection_type === "网口") {
			const r = await call("print_network", {
				payload: form.value, printer: printerName.value, copies: copies.value,
			});
			notice.value = `网口打印成功，日志 ${r.log}`;
		} else {
			const r = await call("get_raw", {
				payload: form.value, printer: printerName.value, copies: copies.value,
			});
			try {
				if (printer.connection_type === "USB") {
					await printViaQzTray(printer.usb_name, r.raw_base64);
				} else {
					await printViaBluetoothBle(printer.bluetooth_name, r.raw_base64);
				}
				const log = await call("log_print", {
					payload: form.value, printer: printerName.value,
					copies: copies.value, result: "成功",
				});
				notice.value = `打印成功，日志 ${log.log}`;
			} catch (sendErr) {
				await call("log_print", {
					payload: form.value, printer: printerName.value,
					copies: copies.value, result: "失败", message: String(sendErr.message || sendErr),
				}).catch(() => {});
				throw sendErr;
			}
		}
	} catch (e) {
		error.value = `打印失败：${e.message || e}`;
	} finally {
		printing.value = false;
	}
}

function browserFallback() {
	try {
		printViaBrowser(previewHtml.value);
	} catch (e) {
		error.value = e.message || String(e);
	}
}

function restart() {
	step.value = 1;
	notice.value = "";
	error.value = "";
}

// ---- 网页全局扫码监听（连线枪/PDA 键盘模式）----
const scanThreshold = ref(50);
const scanFlash = ref(false);
let scanHandle = null;

function onThreshold() {
	if (scanHandle) scanHandle.detector.setMaxIntervalMs(scanThreshold.value);
}

async function applyScanResult(d, code) {
	if (!d || !d.found) {
		beep(false);
		error.value = `扫码未识别：${code}（${(d && d.message) || "未找到批次、物料或库位"}）`;
		return;
	}
	beep(true);
	scanFlash.value = true;
	setTimeout(() => (scanFlash.value = false), 600);
	error.value = "";
	if (d.code_type === "warehouse") {
		form.value.warehouse = d.warehouse;
		notice.value = `已扫库位：${d.warehouse}`;
	} else {
		form.value.item_code = d.item_code;
		form.value.item_name = d.item_name || "";
		batches.value = await call("search_batches", { item_code: d.item_code }).catch(() => []);
		form.value.batch_no =
			d.code_type === "batch" ? d.batch_no : batches.value.length ? batches.value[0].batch_no : "";
		notice.value =
			d.code_type === "batch"
				? `已扫批次：${d.batch_no}（${d.item_code}）`
				: `已扫物料：${d.item_code} ${form.value.item_name}`;
	}
	step.value = 1;
}

async function onGunScan(code) {
	try {
		let d;
		if (window.frappe && window.frappe.call) {
			d = (await window.frappe.call("erpnext.panhub_warehouse.pda_api.pda_lookup", { code })).message;
		} else {
			const res = await fetch("/api/method/erpnext.panhub_warehouse.pda_api.pda_lookup", {
				method: "POST",
				headers: { "Content-Type": "application/json", Accept: "application/json" },
				body: JSON.stringify({ code }),
			});
			if (!res.ok) throw new Error(`HTTP ${res.status}`);
			d = (await res.json()).message;
		}
		itemQuery.value = "";
		warehouseQuery.value = "";
		await applyScanResult(d, code);
	} catch (e) {
		beep(false);
		error.value = `扫码查询失败：${e.message || e}`;
	}
}

onBeforeUnmount(() => {
	if (scanHandle) scanHandle.detach();
});

onMounted(async () => {
	// Desk 首页的全局监听若还在，先卸掉，避免一次扫码双触发
	if (window.__panhubScanWedge) {
		window.__panhubScanWedge.detach();
		window.__panhubScanWedge = null;
	}
	scanHandle = attachScanWedge({
		maxIntervalMs: scanThreshold.value,
		onScan: onGunScan,
		onDuplicate: (code) => {
			notice.value = `重复扫码（冷却中）：${code}`;
		},
	});
	try {
		const r = await call("get_settings");
		settings.value = r.settings;
		sizes.value = r.sizes;
		materialTypes.value = r.material_types;
		onMaterialType();
		// Desk 首页扫码带入（panhub_scan bundle 存 sessionStorage）
		const pending = sessionStorage.getItem("panhub_pending_scan");
		if (pending) {
			sessionStorage.removeItem("panhub_pending_scan");
			const d = JSON.parse(pending);
			await applyScanResult(d, d.code);
		}
	} catch (e) {
		error.value = `加载标签设置失败：${e.message || e}`;
	}
});
</script>

<style scoped>
.panhub-label { padding: 1rem; max-width: 720px; }
.panhub-label label { display: block; margin-top: 0.75rem; font-weight: 600; }
.panhub-label .btn { margin: 1rem 0.5rem 0 0; }
.steps { display: flex; gap: 1rem; list-style: none; padding: 0; color: #888; }
.steps .active { color: #000; font-weight: bold; }
.printer-option { font-weight: normal; }
.scan-threshold { display: inline-block; margin: 0 0.5rem; font-weight: normal; }
.scan-threshold input { width: 4.5rem; }
.scan-flash { outline: 3px solid #28a745; }
</style>

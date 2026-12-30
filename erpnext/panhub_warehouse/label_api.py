"""磐枢仓储 · 条码标签 whitelist API（从零新写）。

纯逻辑在 label.py（无 frappe 依赖）；本文件只做权限、DocType 读写与组装。
三路打印：
- 网口：服务端 socket 直发（print_network）。
- 蓝牙 / USB：服务端生成原始指令 base64 返回（get_raw），前端经
  Web Bluetooth (BLE) / QZ Tray 发送，发送结果回调用 log_print 记账。
"""

import base64
import json

import frappe

from erpnext.panhub_warehouse import label as label_logic

SETTINGS_DOCTYPE = "Panhub Label Settings"
PRINTER_DOCTYPE = "Panhub Printer"
LOG_DOCTYPE = "Panhub Label Print Log"


def _parse(payload):
	if isinstance(payload, str):
		return json.loads(payload) if payload else {}
	return dict(payload or {})


def _settings_dict():
	doc = frappe.get_single(SETTINGS_DOCTYPE)
	data = {k: doc.get(k) for k in label_logic.DEFAULT_SETTINGS}
	return {k: (v if v is not None else label_logic.DEFAULT_SETTINGS[k]) for k, v in data.items()}


def _enrich_payload(payload):
	"""按物料/批次自动带入品名等字段（联动分步：字段自动带入）。"""
	payload = dict(payload)
	if payload.get("item_code") and not payload.get("item_name"):
		payload["item_name"] = frappe.db.get_value("Item", payload["item_code"], "item_name") or ""
	if payload.get("batch_no") and not payload.get("item_code"):
		payload["item_code"] = frappe.db.get_value("Batch", payload["batch_no"], "item") or ""
		if payload["item_code"] and not payload.get("item_name"):
			payload["item_name"] = (
				frappe.db.get_value("Item", payload["item_code"], "item_name") or ""
			)
	if not payload.get("date"):
		payload["date"] = frappe.utils.today()
	return payload


def _build(payload):
	return label_logic.build_label(_enrich_payload(payload), _settings_dict())


def _printer(printer_name):
	if not printer_name:
		printer_name = frappe.db.get_value(
			PRINTER_DOCTYPE, {"is_default": 1, "enabled": 1}, "name"
		)
	if not printer_name:
		frappe.throw("未指定打印机，且没有启用的默认打印机，请先建打印机档案")
	doc = frappe.get_doc(PRINTER_DOCTYPE, printer_name)
	if not doc.enabled:
		frappe.throw(f"打印机「{printer_name}」未启用")
	return doc


def _write_log(payload, label, printer, copies, result, message=""):
	doc = frappe.get_doc(
		{
			"doctype": LOG_DOCTYPE,
			"item_code": payload.get("item_code") or None,
			"item_name": payload.get("item_name") or "",
			"batch_no": payload.get("batch_no") or None,
			"warehouse": payload.get("warehouse") or None,
			"material_type": payload.get("material_type") or None,
			"label_size": label["size"],
			"copies": copies,
			"printer": printer.name if printer else None,
			"connection_type": printer.connection_type if printer else None,
			"command_set": printer.command_set if printer else None,
			"barcode_content": label.get("barcode") or "",
			"qr_content": label.get("qr") or "",
			"result": result,
			"message": message,
		}
	)
	doc.insert(ignore_permissions=True)
	return doc.name


@frappe.whitelist()
def get_settings():
	"""读标签设置（Single）+ 四档尺寸表 + 物料类型，供前端联动。"""
	return {
		"settings": _settings_dict(),
		"sizes": label_logic.LABEL_SIZES,
		"material_types": list(label_logic.MATERIAL_TYPES),
		"default_size_by_material": label_logic.DEFAULT_SIZE_BY_MATERIAL,
	}


@frappe.whitelist()
def save_settings(settings):
	"""写标签设置（仅 System Manager / Stock Manager）。"""
	frappe.only_for(("System Manager", "Stock Manager"))
	data = _parse(settings)
	doc = frappe.get_single(SETTINGS_DOCTYPE)
	for key in label_logic.DEFAULT_SETTINGS:
		if key in data:
			doc.set(key, data[key])
	doc.save()
	return {"ok": True, "settings": _settings_dict()}


@frappe.whitelist()
def list_printers(only_enabled=1):
	filters = {"enabled": 1} if int(only_enabled or 0) else {}
	return frappe.get_all(
		PRINTER_DOCTYPE,
		filters=filters,
		fields=[
			"name", "printer_name", "connection_type", "command_set",
			"default_label_size", "dpi", "enabled", "is_default",
			"ip_address", "port", "bluetooth_name", "usb_name",
		],
		order_by="is_default desc, printer_name asc",
	)


@frappe.whitelist()
def qr_preview(text, error_level="Q", margin=2):
	"""单二维码预览 SVG（前端 QrCode 组件用，纠错等级可调）。"""
	svg, err = label_logic.qr_svg(
		text, scale=4, error_level=error_level, margin=int(margin or 2)
	)
	return {"svg": svg or "", "error": err, "text": text or ""}


@frappe.whitelist()
def preview(payload):
	"""标签预览：返回排版数据 + 服务端 HTML/SVG 预览。"""
	data = _parse(payload)
	label = _build(data)
	return {"label": label, "html": label_logic.preview_html(label)}


@frappe.whitelist()
def get_raw(payload, printer=None, copies=1):
	"""生成原始指令 base64（蓝牙/USB 前端发送用）；不记账，发送后调 log_print。"""
	data = _parse(payload)
	doc = _printer(printer)
	label = _build({**data, "label_size": data.get("label_size") or doc.default_label_size})
	raw = label_logic.build_raw(
		label, command_set=doc.command_set, copies=int(copies or 1), dpi=int(doc.dpi or 203)
	)
	return {
		"label": label,
		"printer": doc.name,
		"connection_type": doc.connection_type,
		"command_set": doc.command_set,
		"copies": int(copies or 1),
		"raw_base64": base64.b64encode(raw).decode("ascii"),
		"byte_length": len(raw),
	}


@frappe.whitelist()
def print_network(payload, printer=None, copies=1):
	"""网口打印：服务端 socket 直发并记日志（成功/失败都记）。"""
	data = _parse(payload)
	doc = _printer(printer)
	if doc.connection_type != "网口":
		frappe.throw(f"打印机「{doc.name}」是{doc.connection_type}连接，不能走网口直发")
	copies = int(copies or 1)
	label = _build({**data, "label_size": data.get("label_size") or doc.default_label_size})
	raw = label_logic.build_raw(label, command_set=doc.command_set, copies=copies, dpi=int(doc.dpi or 203))
	try:
		result = label_logic.send_to_network_printer(doc.ip_address, doc.port, raw)
	except Exception as exc:
		_write_log(data, label, doc, copies, "失败", str(exc))
		frappe.throw(f"网口打印失败（{doc.ip_address}:{doc.port}）：{exc}")
	log_name = _write_log(data, label, doc, copies, "成功", f"已发送 {result['bytes_sent']} 字节")
	return {"ok": True, "log": log_name, **result}


@frappe.whitelist()
def log_print(payload, printer=None, copies=1, result="成功", message=""):
	"""蓝牙/USB 前端发送后回调用：记打印日志计数。"""
	data = _parse(payload)
	doc = _printer(printer) if printer else None
	label = _build(data)
	log_name = _write_log(
		data, label, doc, int(copies or 1),
		"成功" if result == "成功" else "失败", message or "",
	)
	return {"ok": True, "log": log_name}


@frappe.whitelist()
def print_summary(days=30):
	"""近 N 天打印计数汇总。"""
	since = frappe.utils.add_days(frappe.utils.today(), -int(days or 30))
	logs = frappe.get_all(
		LOG_DOCTYPE,
		filters={"creation": (">=", since)},
		fields=["copies", "result", "label_size", "printer"],
	)
	return {"days": int(days or 30), **label_logic.summarize_print_logs(logs)}


@frappe.whitelist()
def search_items(txt=""):
	"""联动分步第一步：物料搜索（编码/品名），返回自动带入字段。"""
	txt = (txt or "").strip()
	filters = {"disabled": 0}
	or_filters = None
	if txt:
		or_filters = {"item_code": ("like", f"%{txt}%"), "item_name": ("like", f"%{txt}%")}
	return frappe.get_all(
		"Item", filters=filters, or_filters=or_filters,
		fields=["item_code", "item_name", "stock_uom"], limit=20,
		order_by="item_code asc",
	)


@frappe.whitelist()
def search_batches(item_code, txt=""):
	"""选物料后联动带出其批次。"""
	filters = {"item": item_code, "disabled": 0}
	if txt:
		filters["name"] = ("like", f"%{txt}%")
	return frappe.get_all(
		"Batch", filters=filters,
		fields=["name as batch_no", "item", "expiry_date"], limit=20,
		order_by="creation desc",
	)


@frappe.whitelist()
def search_warehouses(txt=""):
	filters = {"disabled": 0, "is_group": 0}
	if txt:
		filters["name"] = ("like", f"%{txt}%")
	return frappe.get_all(
		"Warehouse", filters=filters, fields=["name", "warehouse_name"],
		limit=20, order_by="name asc",
	)

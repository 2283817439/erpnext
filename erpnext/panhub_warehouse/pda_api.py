"""PDA 安卓壳 whitelist API（从零新写）。

借鉴登记见 docs/borrowing-map.md：
- 码分类放服务端、前端只分发（GreaterWMS ScanAPP 思路）：pda_lookup
  返回 code_type（batch/item/warehouse/unknown），壳按类型处理。
- 连续扫码批量提交 + client_ref 逐条去重（补 GreaterWMS 无幂等缺口）。

契约见仓内 pda/README.md：pda_lookup / label_raw / pda_submit /
pda_submit_batch。重复提交返回 duplicate，不重复记账。
"""

import json

import frappe

from erpnext.panhub_warehouse import label_api


@frappe.whitelist()
def pda_lookup(code):
	"""扫码查询并分类：批次 → 物料条码/编码 → 库位，查不到明示 unknown。"""
	code = (code or "").strip()
	if not code:
		frappe.throw("扫码内容为空")
	batch = frappe.db.get_value(
		"Batch", code, ["name", "item", "expiry_date"], as_dict=True
	)
	if batch:
		return {
			"found": True, "code_type": "batch", "type": "batch",
			"code": code, "batch_no": batch.name, "item_code": batch.item,
			"item_name": frappe.db.get_value("Item", batch.item, "item_name"),
			"expiry_date": str(batch.expiry_date or ""),
		}
	item_code = frappe.db.get_value("Item Barcode", {"barcode": code}, "parent")
	if not item_code and frappe.db.exists("Item", code):
		item_code = code
	if item_code:
		return {
			"found": True, "code_type": "item", "type": "item", "code": code,
			"item_code": item_code,
			"item_name": frappe.db.get_value("Item", item_code, "item_name"),
		}
	warehouse = frappe.db.get_value(
		"Warehouse", code, ["name", "warehouse_name"], as_dict=True
	)
	if warehouse:
		return {
			"found": True, "code_type": "warehouse", "type": "warehouse",
			"code": code, "warehouse": warehouse.name,
			"warehouse_name": warehouse.warehouse_name,
		}
	return {"found": False, "code_type": "unknown", "code": code,
		"message": "未找到批次、物料或库位"}


@frappe.whitelist()
def label_raw(payload, printer=None, copies=1):
	"""取标签原始指令 base64，PDA 壳蓝牙发送用（同 label_api.get_raw）。"""
	return label_api.get_raw(payload, printer=printer, copies=copies)


def _submit_one(item):
	"""单条提交：client_ref 唯一去重。返回结果 dict，不抛业务异常。"""
	client_ref = (item or {}).get("client_ref")
	if not client_ref:
		return {"ok": False, "client_ref": client_ref, "error": "client_ref 必填"}
	existing = frappe.db.get_value(
		"Panhub Label Print Log",
		{"message": ["like", f"%client_ref={client_ref}%"]}, "name",
	)
	if existing:
		return {"ok": True, "duplicate": True, "client_ref": client_ref,
			"log": existing}
	try:
		out = label_api.log_print(
			item.get("payload") or item,
			printer=item.get("printer"),
			copies=item.get("copies") or 1,
			result=item.get("result") or "成功",
			message=f"client_ref={client_ref}",
		)
	except Exception as exc:
		return {"ok": False, "client_ref": client_ref, "error": str(exc)}
	return {"ok": True, "duplicate": False, "client_ref": client_ref, **out}


@frappe.whitelist()
def pda_submit(client_ref, payload=None, printer=None, copies=1, result="成功"):
	"""PDA 单条作业提交（打印记账）：client_ref 唯一去重。"""
	if not client_ref:
		frappe.throw("client_ref 必填")
	return _submit_one({
		"client_ref": client_ref, "payload": payload, "printer": printer,
		"copies": copies, "result": result,
	})


@frappe.whitelist()
def pda_submit_batch(items):
	"""连续扫码批量提交：逐条去重、逐条回报，单条失败不拖垮整批。

	items: [{client_ref, payload, printer, copies, result}, ...]
	同一批内重复 client_ref 只记第一条，其余标 duplicate。
	"""
	if isinstance(items, str):
		items = json.loads(items) if items else []
	results = []
	seen = set()
	for item in items or []:
		ref = (item or {}).get("client_ref")
		if ref and ref in seen:
			results.append({"ok": True, "duplicate": True, "client_ref": ref})
			continue
		if ref:
			seen.add(ref)
		results.append(_submit_one(item))
	return {
		"ok": all(r.get("ok") for r in results),
		"total": len(results),
		"succeeded": sum(1 for r in results if r.get("ok")),
		"duplicates": sum(1 for r in results if r.get("duplicate")),
		"results": results,
	}

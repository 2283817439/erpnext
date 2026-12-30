"""PDA 安卓壳 whitelist API（从零新写）。

契约见仓内 pda/README.md：pda_lookup / label_raw / pda_submit。
pda_submit 以 client_ref 幂等：重复提交返回 duplicate，不重复记账。
"""

import frappe

from erpnext.panhub_warehouse import label_api


@frappe.whitelist()
def pda_lookup(code):
	"""扫码查询：先按批次号、再按物料条码/编码查，查不到明示。"""
	code = (code or "").strip()
	if not code:
		frappe.throw("扫码内容为空")
	batch = frappe.db.get_value(
		"Batch", code, ["name", "item", "expiry_date"], as_dict=True
	)
	if batch:
		item_name = frappe.db.get_value("Item", batch.item, "item_name")
		return {"found": True, "type": "batch", "batch_no": batch.name,
			"item_code": batch.item, "item_name": item_name,
			"expiry_date": str(batch.expiry_date or "")}
	item_code = frappe.db.get_value("Item Barcode", {"barcode": code}, "parent")
	if not item_code and frappe.db.exists("Item", code):
		item_code = code
	if item_code:
		return {"found": True, "type": "item", "item_code": item_code,
			"item_name": frappe.db.get_value("Item", item_code, "item_name")}
	return {"found": False, "code": code, "message": "未找到批次或物料"}


@frappe.whitelist()
def label_raw(payload, printer=None, copies=1):
	"""取标签原始指令 base64，PDA 壳蓝牙发送用（同 label_api.get_raw）。"""
	return label_api.get_raw(payload, printer=printer, copies=copies)


@frappe.whitelist()
def pda_submit(client_ref, payload=None, printer=None, copies=1, result="成功"):
	"""PDA 作业提交（打印记账）：client_ref 唯一去重，离线重发不重复记。"""
	if not client_ref:
		frappe.throw("client_ref 必填")
	existing = frappe.db.get_value(
		"Panhub Label Print Log", {"message": ["like", f"%client_ref={client_ref}%"]}, "name"
	)
	if existing:
		return {"ok": True, "duplicate": True, "log": existing}
	out = label_api.log_print(
		payload, printer=printer, copies=copies, result=result,
		message=f"client_ref={client_ref}",
	)
	return {"ok": True, "duplicate": False, **out}

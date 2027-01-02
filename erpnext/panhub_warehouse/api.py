"""磐枢仓储 whitelist 接口。

骨架期只提供 ping 状态接口；业务功能（收货建托/抄码/标签/入库/FIFO/PDA）
尚未实现，ping 里明示占位状态，不返回假数据。
"""

import frappe

from erpnext.panhub_warehouse import __version__ as MODULE_VERSION

# 第一期闭环功能清单：status=not_implemented 表示占位未实现，前端须明示。
FEATURES = [
	{"key": "receiving_pallet", "label": "收货建托（联动分步）", "status": "not_implemented"},
	{"key": "gs1_sif_copy_code", "label": "进口抄码 GS1/SIF", "status": "not_implemented"},
	{"key": "label_printing", "label": "标签四档三路打印（蓝牙/USB/网口）", "status": "implemented_unverified"},
	{"key": "putaway", "label": "入库（批次/公斤）", "status": "not_implemented"},
	{"key": "fifo_picking", "label": "FIFO 强制领料", "status": "not_implemented"},
	{"key": "pda_scan", "label": "PDA 扫码", "status": "implemented_unverified"},
]


def _erpnext_version():
	try:
		import erpnext

		return getattr(erpnext, "__version__", None)
	except Exception:
		return None


@frappe.whitelist()
def ping():
	"""返回模块真实状态，供 frappe-ui island 首页与 Desk 兜底页显示。"""
	return {
		"ok": True,
		"module": "Panhub Warehouse",
		"module_label": "磐枢仓储",
		"module_version": MODULE_VERSION,
		"erpnext_version": _erpnext_version(),
		"frappe_version": getattr(frappe, "__version__", None),
		"user": frappe.session.user if getattr(frappe, "session", None) else None,
		"features": FEATURES,
	}


@frappe.whitelist()
def create_pallets_from_receipt(purchase_receipt, bags_per_pallet):
    """收货建托：在官方 Purchase Receipt 基础上，按每托袋数拆托。

    单据确认后联动建托（联动分步定版）；托盘码 PLT-{物料类别}-{日期}-{序号}，
    质检默认待检。返回新建托盘清单。
    """
    from frappe.utils import nowdate

    bags_per_pallet = int(bags_per_pallet)
    if bags_per_pallet <= 0:
        frappe.throw("每托袋数必须大于 0")
    receipt = frappe.get_doc("Purchase Receipt", purchase_receipt)
    if receipt.docstatus != 1:
        frappe.throw("采购入库单未提交确认，不能建托")
    created = []
    date_part = nowdate().replace("-", "")[2:]
    for row in receipt.items:
        remaining = int(row.qty)
        while remaining > 0:
            bags = min(bags_per_pallet, remaining)
            prefix = f"PLT-{row.item_code}-{date_part}-"
            seq = frappe.db.count(
                "Panhub Pallet", {"pallet_code": ["like", prefix + "%"]}) + 1
            pallet = frappe.get_doc({
                "doctype": "Panhub Pallet",
                "pallet_code": f"{prefix}{seq:02d}",
                "item_code": row.item_code,
                "batch_no": getattr(row, "batch_no", None),
                "bag_count": bags,
                "warehouse": row.warehouse,
                "quality_status": "待检",
                "status": "在库",
                "purchase_receipt": receipt.name,
                "supplier": receipt.supplier,
            }).insert()
            created.append(pallet.pallet_code)
            remaining -= bags
    return {"purchase_receipt": receipt.name, "pallets": created,
            "total_pallets": len(created)}

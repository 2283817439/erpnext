import frappe

APP = "erpnext_china"
LABEL = "中国财务报表"
WORKSPACE = "中国财务报表"
ICON_NAME = "cn-account-reporting"
COLOR = "green"
SVG = "/assets/erpnext_china/icons/desktop_icons/china_financial_report.svg"


def _find_desktop_icon(di_cols):
    """按 module_name、label、name 顺序定位，兼容 name 不等于 label 的旧数据。"""
    if "module_name" in di_cols:
        name = frappe.db.get_value("Desktop Icon", {"module_name": LABEL}, "name")
        if name:
            return name
    name = frappe.db.get_value("Desktop Icon", {"label": LABEL}, "name")
    return name or frappe.db.exists("Desktop Icon", LABEL)


def ensure_desktop_icons():
    """Idempotently provide the desktop icon and workspace icon for this app."""
    di_cols = frappe.db.get_table_columns("Desktop Icon")
    ws_cols = frappe.db.get_table_columns("Workspace")

    if frappe.db.exists("Workspace", WORKSPACE):
        for field, value in (("icon", ICON_NAME), ("indicator_color", COLOR)):
            if field in ws_cols and frappe.db.get_value("Workspace", WORKSPACE, field) != value:
                frappe.db.set_value("Workspace", WORKSPACE, field, value, update_modified=False)

    name = _find_desktop_icon(di_cols)
    if not name:
        doc = {
            "doctype": "Desktop Icon",
            "label": LABEL,
            "app": APP,
            "standard": 1,
        }
        if "module_name" in di_cols:
            doc["module_name"] = LABEL
        if "link_type" in di_cols:
            doc.update({"icon_type": "Link", "link_type": "Workspace Sidebar", "link_to": WORKSPACE})
        else:
            doc.update({"type": "link", "link": WORKSPACE, "icon": ICON_NAME, "color": COLOR})
        if "logo_url" in di_cols:
            doc["logo_url"] = SVG
        frappe.get_doc(doc).insert(ignore_permissions=True, ignore_if_duplicate=True)
    else:
        updates = {"label": LABEL}
        if "module_name" in di_cols:
            updates["module_name"] = LABEL
        if "logo_url" in di_cols:
            updates["logo_url"] = SVG
        if "app" in di_cols:
            updates["app"] = APP
        if "link_type" in di_cols:
            updates.update({"icon_type": "Link", "link_type": "Workspace Sidebar", "link_to": WORKSPACE})
        if "logo_url" not in di_cols:
            updates.update({"icon": ICON_NAME, "color": COLOR})
        for field, value in updates.items():
            if field in di_cols and frappe.db.get_value("Desktop Icon", name, field) != value:
                frappe.db.set_value("Desktop Icon", name, field, value, update_modified=False)

    frappe.db.commit()

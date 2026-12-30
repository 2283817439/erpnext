import json

import frappe

APP = "erpnext_china"
LABEL = "中国财务报表"
WORKSPACE = "中国财务报表"
MODULE = "ERPNext China"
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


def _workspace_definition():
    """读取包内 Workspace 定义；读不到时退回最小可用定义。"""
    try:
        path = frappe.get_app_path(
            APP, "erpnext_china", "workspace", WORKSPACE, f"{WORKSPACE}.json"
        )
        with open(path, encoding="utf-8") as f:
            doc = json.load(f)
    except Exception:
        doc = {}

    if not isinstance(doc, dict) or doc.get("doctype") != "Workspace":
        doc = {
            "doctype": "Workspace",
            "name": WORKSPACE,
            "title": WORKSPACE,
            "label": WORKSPACE,
            "module": MODULE,
            "public": 1,
            "content": "[]",
            "links": [],
            "shortcuts": [],
        }

    # PANHUB adapt (v17): 安装钩子可能早于标准 Workspace 同步；这里只带
    # 可移植定义字段，避免把源站 owner/时间戳等元数据写进新站。
    for field in ("creation", "modified", "modified_by", "owner", "docstatus", "idx"):
        doc.pop(field, None)
    doc.update(
        {
            "doctype": "Workspace",
            "name": WORKSPACE,
            "title": WORKSPACE,
            "label": WORKSPACE,
            "module": MODULE,
            "icon": ICON_NAME,
            "indicator_color": COLOR,
        }
    )
    return doc


def _ensure_workspace(ws_cols):
    """Desktop Icon 的动态链接落点在 v17 是 Workspace Sidebar；两者都先补齐。"""
    if not frappe.db.exists("Workspace", WORKSPACE):
        doc = _workspace_definition()
        # 只保留当前站点 Workspace 表实际存在的顶层字段，兼容 v15-v17 字段增减。
        doc = {
            field: value
            for field, value in doc.items()
            if field in ws_cols or field in ("doctype", "name", "links", "shortcuts", "roles")
        }
        try:
            frappe.get_doc(doc).insert(ignore_permissions=True, ignore_if_duplicate=True)
        except Exception:
            # 若完整定义因某个链接对象尚未同步而失败，至少先建最小工作区，
            # 让 after_install/after_migrate 可幂等续装；后续 migrate 会同步完整定义。
            if not frappe.db.exists("Workspace", WORKSPACE):
                minimal = {
                    "doctype": "Workspace",
                    "name": WORKSPACE,
                    "title": WORKSPACE,
                    "label": WORKSPACE,
                    "module": MODULE,
                    "public": 1,
                    "content": "[]",
                    "links": [],
                    "shortcuts": [],
                    "icon": ICON_NAME,
                    "indicator_color": COLOR,
                }
                minimal = {
                    field: value
                    for field, value in minimal.items()
                    if field in ws_cols or field in ("doctype", "name", "links", "shortcuts")
                }
                frappe.get_doc(minimal).insert(
                    ignore_permissions=True, ignore_if_duplicate=True
                )

    for field, value in (("icon", ICON_NAME), ("indicator_color", COLOR)):
        if field in ws_cols and frappe.db.get_value("Workspace", WORKSPACE, field) != value:
            frappe.db.set_value("Workspace", WORKSPACE, field, value, update_modified=False)


def _ensure_workspace_sidebar():
    """v17 Desktop Icon.link_type='Workspace Sidebar'，link_to 必须有同名记录。"""
    if not frappe.db.table_exists("Workspace Sidebar"):
        return

    cols = frappe.db.get_table_columns("Workspace Sidebar")
    if not frappe.db.exists("Workspace Sidebar", WORKSPACE):
        doc = {
            "doctype": "Workspace Sidebar",
            "name": WORKSPACE,
            "title": WORKSPACE,
            "label": WORKSPACE,
            "module": MODULE,
            "app": APP,
            "standard": 1,
            "header_icon": ICON_NAME,
            "icon": ICON_NAME,
            "items": [],
        }
        doc = {
            field: value
            for field, value in doc.items()
            if field in cols or field in ("doctype", "name", "items")
        }
        frappe.get_doc(doc).insert(ignore_permissions=True, ignore_if_duplicate=True)

    for field, value in (
        ("title", WORKSPACE),
        ("label", WORKSPACE),
        ("module", MODULE),
        ("app", APP),
        ("standard", 1),
        ("header_icon", ICON_NAME),
        ("icon", ICON_NAME),
    ):
        if field in cols and frappe.db.get_value("Workspace Sidebar", WORKSPACE, field) != value:
            frappe.db.set_value(
                "Workspace Sidebar", WORKSPACE, field, value, update_modified=False
            )


def ensure_desktop_icons():
    """Idempotently provide the workspace, sidebar, and desktop icon for this app."""
    di_cols = frappe.db.get_table_columns("Desktop Icon")
    ws_cols = frappe.db.get_table_columns("Workspace")

    # PANHUB adapt (v17): after_install 时标准 Workspace/Workspace Sidebar
    # 可能尚未同步，而 Desktop Icon 插入会校验动态链接；必须先补齐落点，
    # 否则半装站点每次续装都会在同一处 LinkValidationError。
    _ensure_workspace(ws_cols)
    _ensure_workspace_sidebar()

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

from . import __version__ as app_version

app_name = "erpnext_china"
app_title = "ERPNext China"
app_publisher = "yuxinyong"
app_description = "ERPNext China"
app_email = "yuxinyong@163.com"
app_license = "MIT"

after_install = [
	"erpnext_china.setup.install.after_install",
	"erpnext_china.desktop_icons.ensure_desktop_icons",
]
after_migrate = "erpnext_china.desktop_icons.ensure_desktop_icons"

setup_wizard_requires = "assets/erpnext_china/js/setup_wizard.js"

# In Frappe v16+ the icon path is served from /assets/, while v15 uses the
# app-relative path. Detect the major version and set the prefix accordingly.
try:
    import frappe

    _frappe_major = int(str(frappe.__version__).split(".")[0])
except Exception:
    _frappe_major = 15

_icon_prefix = "/assets/" if _frappe_major >= 16 else ""

app_include_icons = [
    f"{_icon_prefix}erpnext_china/icons/account_report.svg",
    f"{_icon_prefix}erpnext_china/icons/cn_account_report.svg",
]

web_include_icons = [
    f"{_icon_prefix}erpnext_china/icons/account_report.svg",
    f"{_icon_prefix}erpnext_china/icons/cn_account_report.svg",
]

doctype_js = {
    "Purchase Order": "public/js/purchase_order.js",
    "Sales Order": "public/js/sales_order.js",
    "Sales Invoice": "public/js/sales_invoice.js",
}

override_whitelisted_methods = {
    "erpnext.accounts.doctype.account.chart_of_accounts.chart_of_accounts.get_charts_for_country":
        "erpnext_china.chart_of_accounts.custom_accounts.custom_account.get_charts_for_country",

    "erpnext.accounts.doctype.account.chart_of_accounts.chart_of_accounts.get_chart":
        "erpnext_china.chart_of_accounts.custom_accounts.custom_account.get_chart",

    "erpnext.accounts.utils.get_coa":
        "erpnext_china.chart_of_accounts.custom_accounts.custom_account.get_coa",

    "frappe.desk.treeview.get_all_nodes":
        "erpnext_china.chart_of_accounts.custom_accounts.custom_account.get_all_nodes",
}


doc_events = {
    # 公司初始化相关事件
    "Company": {
        "before_insert": "erpnext_china.doc_events.company_before_insert",
        "on_update": "erpnext_china.doc_events.company_on_update",
        "after_insert": "erpnext_china.doc_events.company_after_insert",
    },

    # 针对所有单据：
    # 只要 DocType 上存在 in_words / base_in_words 字段，
    # 就强制改成中文金额大写。
    "*": {
        "validate": "erpnext_china.print_utils.set_chinese_in_words",
        "before_save": "erpnext_china.print_utils.set_chinese_in_words",
        "before_submit": "erpnext_china.print_utils.set_chinese_in_words",
    },
}


jinja = {
    "methods": [
        "erpnext_china.print_utils.cn_money_in_words",
        "erpnext_china.print_utils.money_in_words",
        "erpnext_china.print_utils.get_owner_username",
        "erpnext_china.print_utils.get_submit_username",
    ]
}

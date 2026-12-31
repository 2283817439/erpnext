import frappe
from frappe.www.login import get_context as get_frappe_login_context

no_cache = True


def get_context(context):
	"""Render the PANHUB sign-in page using Frappe's native login context."""
	get_frappe_login_context(context)
	context.title = "登录磐枢 PANHUB"
	context.no_header = True
	context.brand_name = "磐枢 PANHUB"
	context.brand_description = "面向中国企业的一体化管理平台"
	context.login_label = "账号 / 邮箱"
	context.year = frappe.utils.now_datetime().year

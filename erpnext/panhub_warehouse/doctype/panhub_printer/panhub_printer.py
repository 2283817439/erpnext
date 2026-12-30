"""磐枢仓储 · Panhub Printer 打印机档案（从零新写）。"""

import frappe
from frappe.model.document import Document


class PanhubPrinter(Document):
	def validate(self):
		if self.connection_type == "网口" and not self.ip_address:
			frappe.throw("网口打印机必须填写 IP 地址")
		if self.connection_type == "网口" and not (1 <= int(self.port or 0) <= 65535):
			frappe.throw("网口打印机端口须在 1–65535 之间")
		if self.connection_type == "蓝牙" and not self.bluetooth_name:
			frappe.throw("蓝牙打印机必须填写蓝牙名称（BLE 广播名）")
		if self.is_default:
			frappe.db.sql(
				"UPDATE `tabPanhub Printer` SET is_default=0 WHERE name!=%s", (self.name,)
			)

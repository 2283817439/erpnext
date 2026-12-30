"""借鉴批次纯逻辑测试：二维码纠错等级 + PDA 批量提交去重（桩 frappe）。

本地跑：python3 -m unittest discover -s erpnext/panhub_warehouse/tests -v
"""

import importlib.util
import os
import sys
import types
import unittest

_HERE = os.path.dirname(os.path.abspath(__file__))


def _load(name, filename):
	spec = importlib.util.spec_from_file_location(
		name, os.path.join(_HERE, "..", filename)
	)
	mod = importlib.util.module_from_spec(spec)
	spec.loader.exec_module(mod)
	return mod


label = _load("panhub_label_b", "label.py")


class TestQrLevels(unittest.TestCase):
	def test_bad_level(self):
		svg, err = label.qr_svg("ABC", error_level="X")
		self.assertIsNone(svg)
		self.assertIn("纠错等级", err)

	def test_empty(self):
		svg, err = label.qr_svg("")
		self.assertIsNone(svg)
		self.assertIn("为空", err)


class TestBatchDedupe(unittest.TestCase):
	"""桩 frappe + label_api，验 pda_submit_batch 逐条去重与失败隔离。"""

	def setUp(self):
		self.logged = []
		frappe = types.ModuleType("frappe")
		frappe.whitelist = lambda *a, **k: (lambda fn: fn)
		frappe.throw = lambda msg: (_ for _ in ()).throw(Exception(msg))
		logged = self.logged

		class DB:
			@staticmethod
			def get_value(doctype, filters, field):
				# 已记账的 client_ref 视为已存在
				like = filters["message"][1]
				ref = like.strip("%").split("client_ref=")[-1]
				return "LOG-1" if ref in logged else None

		frappe.db = DB()
		label_api = types.ModuleType("label_api")

		def log_print(payload, printer=None, copies=1, result="成功", message=""):
			ref = message.split("client_ref=")[-1]
			if (payload or {}).get("fail"):
				raise Exception("模拟失败")
			logged.append(ref)
			return {"ok": True, "log": f"LOG-{ref}"}

		label_api.log_print = log_print
		label_api.get_raw = lambda *a, **k: {}
		erpnext_pkg = types.ModuleType("erpnext")
		wh_pkg = types.ModuleType("erpnext.panhub_warehouse")
		wh_pkg.label_api = label_api
		sys.modules.update({
			"frappe": frappe,
			"erpnext": erpnext_pkg,
			"erpnext.panhub_warehouse": wh_pkg,
			"erpnext.panhub_warehouse.label_api": label_api,
		})
		self.pda = _load("panhub_pda_api_b", "pda_api.py")

	def test_batch_dedupe_and_failure_isolation(self):
		out = self.pda.pda_submit_batch([
			{"client_ref": "a", "payload": {"code": "1"}},
			{"client_ref": "a", "payload": {"code": "1"}},  # 同批重复
			{"client_ref": "b", "payload": {"fail": True}},  # 单条失败
			{"client_ref": "c", "payload": {"code": "3"}},
			{"payload": {}},  # 缺 client_ref
		])
		self.assertEqual(out["total"], 5)
		self.assertEqual(out["succeeded"], 3)
		self.assertEqual(out["duplicates"], 1)
		self.assertEqual(self.logged, ["a", "c"])
		# 重发整批：已记账的变 duplicate，不重复记
		out2 = self.pda.pda_submit_batch([
			{"client_ref": "a", "payload": {"code": "1"}},
			{"client_ref": "c", "payload": {"code": "3"}},
		])
		self.assertEqual(out2["duplicates"], 2)
		self.assertEqual(self.logged, ["a", "c"])


if __name__ == "__main__":
	unittest.main()

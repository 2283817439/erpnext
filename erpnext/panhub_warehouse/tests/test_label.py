"""条码标签纯逻辑单元测试（unittest，无 frappe 依赖）。

本地跑：cd ~/workspace/projects/erpnext-fresh && python3 -m unittest discover -s erpnext/panhub_warehouse/tests -v
（label.py 以文件路径加载，避免 import erpnext 包触发 frappe 依赖。）
"""

import importlib.util
import os
import unittest

_HERE = os.path.dirname(os.path.abspath(__file__))
_SPEC = importlib.util.spec_from_file_location(
	"panhub_label", os.path.join(_HERE, "..", "label.py")
)
label = importlib.util.module_from_spec(_SPEC)
_SPEC.loader.exec_module(label)

PAYLOAD = {
	"item_code": "ITEM-001",
	"item_name": "冷冻鸡胸肉",
	"batch_no": "B20261230-01",
	"warehouse": "成品仓-A01",
	"qty": 25.5,
	"uom": "公斤",
	"date": "2026-12-30",
	"material_type": "成品",
}


class TestSizes(unittest.TestCase):
	def test_four_sizes(self):
		self.assertEqual(set(label.LABEL_SIZES), {"40x30", "60x40", "100x60", "100x130"})

	def test_normalize(self):
		self.assertEqual(label.normalize_size("40×30"), "40x30")
		self.assertEqual(label.normalize_size("100X130mm"), "100x130")
		with self.assertRaises(ValueError):
			label.normalize_size("50x50")

	def test_resolve_priority(self):
		# 显式 > 设置按物料类型 > 内置默认
		self.assertEqual(label.resolve_size("成品", {"size_finished": "40x30"}, "60x40"), "60x40")
		self.assertEqual(label.resolve_size("成品", {"size_finished": "40x30"}), "40x30")
		self.assertEqual(label.resolve_size("原料"), "100x130")
		self.assertEqual(label.resolve_size("辅料"), "60x40")
		self.assertEqual(label.resolve_size(None), "60x40")


class TestBuildLabel(unittest.TestCase):
	def test_default_finished(self):
		data = label.build_label(PAYLOAD)
		self.assertEqual(data["size"], "100x60")
		self.assertEqual(data["barcode"], "B20261230-01")  # 默认来源=批次号
		self.assertEqual(data["qr"], "B20261230-01")
		labels = [line["label"] for line in data["lines"]]
		self.assertIn("品名", labels)
		self.assertIn("数量", labels)

	def test_field_visibility_and_switches(self):
		settings = {"show_batch": 0, "show_qty": 0, "enable_qr": 0, "barcode_source": "物料编码"}
		data = label.build_label(PAYLOAD, settings)
		labels = [line["label"] for line in data["lines"]]
		self.assertNotIn("批次", labels)
		self.assertNotIn("数量", labels)
		self.assertEqual(data["qr"], "")
		self.assertEqual(data["barcode"], "ITEM-001")

	def test_truncate_cjk(self):
		self.assertEqual(label.display_width("冷冻鸡"), 6)
		out = label.truncate("冷冻鸡胸肉冷冻鸡胸肉", 7)
		self.assertTrue(out.endswith("…"))
		self.assertLessEqual(label.display_width(out), 7)

	def test_small_label_line_cap(self):
		data = label.build_label({**PAYLOAD, "label_size": "40x30", "pallet_no": "P001"})
		self.assertLessEqual(len(data["lines"]), label.LABEL_SIZES["40x30"]["max_lines"])


class TestCode128(unittest.TestCase):
	def test_widths_table(self):
		self.assertEqual(len(label._CODE128_WIDTHS), 107)
		for i, widths in enumerate(label._CODE128_WIDTHS):
			self.assertEqual(sum(int(d) for d in widths), 13 if i == 106 else 11, i)

	def test_values_checksum(self):
		# StartB=104, 'A'=33 → (104+33)%103=34
		self.assertEqual(label.code128b_values("A"), [104, 33, 34, 106])
		with self.assertRaises(ValueError):
			label.code128b_values("中文")
		with self.assertRaises(ValueError):
			label.code128b_values("")

	def test_svg(self):
		svg = label.code128_svg("B20261230-01")
		self.assertIn("<svg", svg)
		self.assertIn("B20261230-01", svg)
		self.assertIn("<rect", svg)


class TestRawCommands(unittest.TestCase):
	def setUp(self):
		self.data = label.build_label(PAYLOAD)

	def test_tspl(self):
		raw = label.build_tspl(self.data, copies=2)
		text = raw.decode("gb18030")
		self.assertIn("SIZE 100 mm,60 mm", text)
		self.assertIn('"128"', text)  # Code128 原生指令
		self.assertIn("QRCODE", text)
		self.assertIn("PRINT 2,1", text)
		self.assertIn("冷冻鸡胸肉", text)  # 中文文本

	def test_escpos(self):
		raw = label.build_escpos(self.data, copies=1)
		self.assertTrue(raw.startswith(b"\x1b@"))
		self.assertIn(b"\x1dk\x49", raw)  # GS k 73 Code128
		self.assertIn(b"{BB20261230-01", raw)
		self.assertIn(b"\x1d(k", raw)  # GS ( k QR
		self.assertIn("冷冻鸡胸肉".encode("gb18030"), raw)

	def test_build_raw_dispatch(self):
		self.assertEqual(
			label.build_raw(self.data, "TSPL"), label.build_tspl(self.data)
		)
		with self.assertRaises(ValueError):
			label.build_raw(self.data, "ZPL")


class TestNetworkAndSummary(unittest.TestCase):
	def test_send_injected_socket(self):
		sent = {}

		class FakeSocket:
			def settimeout(self, t):
				sent["timeout"] = t

			def connect(self, addr):
				sent["addr"] = addr

			def sendall(self, data):
				sent["data"] = data

			def close(self):
				sent["closed"] = True

		result = label.send_to_network_printer(
			"192.168.1.50", 9100, b"RAW", socket_factory=FakeSocket
		)
		self.assertEqual(result["bytes_sent"], 3)
		self.assertEqual(sent["addr"], ("192.168.1.50", 9100))
		self.assertTrue(sent["closed"])
		with self.assertRaises(ValueError):
			label.send_to_network_printer("", 9100, b"RAW", socket_factory=FakeSocket)

	def test_summary(self):
		logs = [
			{"copies": 2, "result": "成功", "label_size": "100x60", "printer": "P1"},
			{"copies": 3, "result": "失败", "label_size": "60x40", "printer": "P1"},
			{"copies": 1, "result": "成功", "label_size": "100x60", "printer": "P2"},
		]
		s = label.summarize_print_logs(logs)
		self.assertEqual(s["total_copies"], 6)
		self.assertEqual(s["success_copies"], 3)
		self.assertEqual(s["failed_jobs"], 1)
		self.assertEqual(s["by_size"]["100x60"], 3)
		self.assertEqual(s["by_printer"]["P1"], 5)


class TestPreview(unittest.TestCase):
	def test_preview_html(self):
		html_out = label.preview_html(label.build_label(PAYLOAD))
		self.assertIn("panhub-label-preview", html_out)
		self.assertIn("冷冻鸡胸肉", html_out)
		self.assertIn("<svg", html_out)  # Code128 SVG
		# PyQRCode 本地未装时应明示占位而非伪造；装了则应有第二个 svg
		self.assertTrue("二维码预览占位" in html_out or html_out.count("<svg") >= 2)


if __name__ == "__main__":
	unittest.main()

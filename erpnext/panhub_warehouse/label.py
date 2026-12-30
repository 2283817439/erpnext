"""磐枢仓储 · 条码标签纯逻辑（无 frappe 依赖，可单测）。

从零新写。设计：标签四档 40x30 / 60x40 / 100x60 / 100x130（mm），
Code128 一维码 + 二维码，蓝牙 / USB / 网口三路打印，打印机档案 + 联动分步。

依赖核查（2026-12-30，develop 基线）：
- Frappe pyproject 含 PyQRCode~=1.2.1 → 二维码预览优先用 pyqrcode（可选导入，
  缺失时预览降级为占位框并明示，不假装生成）；ERPNext 含 pypng（PyQRCode PNG 用）。
- ERPNext/Frappe 均无 python-barcode / qrcode → Code128 预览用本文件自写
  Code128B 编码器（ISO/IEC 15417 标准宽度表，事实性标准数据）；实际打印走
  打印机原生 BARCODE / GS k 指令，由打印机编码，不依赖条码库。
- 前端一维码预览用 Frappe 已带 JsBarcode（package.json jsbarcode，Barcode 控件在用）。
故无需 vendor 第三方库。
"""

import html
import socket
import unicodedata

# ---------------------------------------------------------------- 尺寸与类型

LABEL_SIZES = {
	"40x30": {"width_mm": 40, "height_mm": 30, "label": "40×30mm", "max_lines": 4, "font_scale": 1},
	"60x40": {"width_mm": 60, "height_mm": 40, "label": "60×40mm", "max_lines": 6, "font_scale": 1},
	"100x60": {"width_mm": 100, "height_mm": 60, "label": "100×60mm", "max_lines": 8, "font_scale": 2},
	"100x130": {"width_mm": 100, "height_mm": 130, "label": "100×130mm", "max_lines": 14, "font_scale": 2},
}

MATERIAL_TYPES = ("成品", "原料", "辅料", "内包材", "外包材")

# 物料类型 → 默认尺寸（可被 Panhub Label Settings 覆盖）
DEFAULT_SIZE_BY_MATERIAL = {
	"成品": "100x60",
	"原料": "100x130",
	"辅料": "60x40",
	"内包材": "60x40",
	"外包材": "100x60",
}

CONNECTION_TYPES = ("蓝牙", "USB", "网口")
COMMAND_SETS = ("TSPL", "ESC-POS")

DEFAULT_SETTINGS = {
	"size_finished": "100x60",
	"size_raw": "100x130",
	"size_auxiliary": "60x40",
	"size_inner_pack": "60x40",
	"size_outer_pack": "100x60",
	"show_item_name": 1,
	"show_item_code": 1,
	"show_batch": 1,
	"show_warehouse": 1,
	"show_qty": 1,
	"show_date": 1,
	"enable_barcode": 1,
	"enable_qr": 1,
	"barcode_source": "批次号",
	"qr_source": "批次号",
	"company_name": "",
	"default_copies": 1,
}

_SIZE_FIELD_BY_MATERIAL = {
	"成品": "size_finished",
	"原料": "size_raw",
	"辅料": "size_auxiliary",
	"内包材": "size_inner_pack",
	"外包材": "size_outer_pack",
}


def normalize_size(size):
	"""接受 '40x30' / '40×30' / '40X30mm' 等写法，返回标准键；非法抛 ValueError。"""
	if not size:
		raise ValueError("标签尺寸不能为空")
	key = str(size).strip().lower().replace("×", "x").replace("mm", "").replace(" ", "")
	if key not in LABEL_SIZES:
		raise ValueError(f"不支持的标签尺寸：{size}（可选 {'/'.join(LABEL_SIZES)}）")
	return key


def resolve_size(material_type=None, settings=None, explicit=None):
	"""尺寸解析优先级：显式指定 > 设置里按物料类型 > 内置默认 > 60x40。"""
	if explicit:
		return normalize_size(explicit)
	settings = settings or {}
	field = _SIZE_FIELD_BY_MATERIAL.get(material_type or "")
	if field and settings.get(field):
		return normalize_size(settings[field])
	return DEFAULT_SIZE_BY_MATERIAL.get(material_type or "", "60x40")


# ---------------------------------------------------------------- 文本裁剪


def display_width(text):
	"""显示宽度：东亚宽字符记 2，其余记 1。"""
	return sum(2 if unicodedata.east_asian_width(ch) in ("W", "F") else 1 for ch in str(text))


def truncate(text, max_width):
	"""按显示宽度裁剪，超宽以 … 结尾。"""
	text = "" if text is None else str(text)
	if display_width(text) <= max_width:
		return text
	out, width = [], 0
	for ch in text:
		w = 2 if unicodedata.east_asian_width(ch) in ("W", "F") else 1
		if width + w > max_width - 1:
			break
		out.append(ch)
		width += w
	return "".join(out) + "…"


# ---------------------------------------------------------------- 标签数据


def _source_value(source, payload):
	mapping = {
		"物料编码": payload.get("item_code"),
		"批次号": payload.get("batch_no") or payload.get("item_code"),
		"托号": payload.get("pallet_no") or payload.get("batch_no") or payload.get("item_code"),
		"库位": payload.get("warehouse"),
		"自定义": payload.get("custom_code"),
	}
	return (mapping.get(source) or "") if source else ""


def build_label(payload, settings=None):
	"""把业务字段 + 设置裁剪成可排版的标签数据（纯函数）。

	payload: item_code/item_name/batch_no/warehouse/qty/uom/date/material_type/
	         pallet_no/custom_code/label_size(可选显式尺寸)
	返回 dict：size/width_mm/height_mm/lines[{label,value}]/barcode/qr/title
	"""
	payload = dict(payload or {})
	settings = {**DEFAULT_SETTINGS, **(settings or {})}
	size = resolve_size(payload.get("material_type"), settings, payload.get("label_size"))
	spec = LABEL_SIZES[size]
	# 每行可容纳显示宽度：约 width_mm / 2.2（203dpi 小字经验值），大档字大故减半密度
	max_w = max(12, int(spec["width_mm"] / (2.2 if spec["font_scale"] == 1 else 3.0)))

	lines = []

	def add(show_key, label, value):
		if settings.get(show_key) and value not in (None, ""):
			lines.append({"label": label, "value": truncate(value, max_w)})

	add("show_item_name", "品名", payload.get("item_name"))
	add("show_item_code", "编码", payload.get("item_code"))
	add("show_batch", "批次", payload.get("batch_no"))
	if payload.get("pallet_no"):
		lines.append({"label": "托号", "value": truncate(payload["pallet_no"], max_w)})
	add("show_warehouse", "库位", payload.get("warehouse"))
	if settings.get("show_qty") and payload.get("qty") not in (None, ""):
		qty = payload["qty"]
		qty_text = f"{qty:g}" if isinstance(qty, (int, float)) else str(qty)
		lines.append({"label": "数量", "value": truncate(f"{qty_text} {payload.get('uom') or ''}".strip(), max_w)})
	add("show_date", "日期", payload.get("date"))

	barcode = _source_value(settings.get("barcode_source"), payload) if settings.get("enable_barcode") else ""
	qr = _source_value(settings.get("qr_source"), payload) if settings.get("enable_qr") else ""
	# 显式传入的码内容优先（前端/上游已算好时）
	barcode = payload.get("barcode_content") or barcode
	qr = payload.get("qr_content") or qr
	if not settings.get("enable_barcode"):
		barcode = ""
	if not settings.get("enable_qr"):
		qr = ""

	return {
		"size": size,
		"size_label": spec["label"],
		"width_mm": spec["width_mm"],
		"height_mm": spec["height_mm"],
		"font_scale": spec["font_scale"],
		"title": truncate(settings.get("company_name") or "磐枢仓储", max_w),
		"material_type": payload.get("material_type") or "",
		"lines": lines[: spec["max_lines"]],
		"barcode": str(barcode or ""),
		"qr": str(qr or ""),
	}


# ---------------------------------------------------------------- Code128B

# ISO/IEC 15417 标准宽度表：值 0..106 的条/空宽度（模块数），106 为 Stop(13 模块)。
_CODE128_WIDTHS = (
	"212222 222122 222221 121223 121322 131222 122213 122312 132212 221213 "
	"221312 231212 112232 122132 122231 113222 123122 123221 223211 221132 "
	"221231 213212 223112 312131 311222 321122 321221 312212 322112 322211 "
	"212123 212321 232121 111323 131123 131321 112313 132113 132311 211313 "
	"231113 231311 112133 112331 132131 113123 113321 133121 313121 211331 "
	"231131 213113 213311 213131 311123 311321 331121 312113 312311 332111 "
	"314111 221411 431111 111224 111422 121124 121421 141122 141221 112214 "
	"112412 122114 122411 142112 142211 241211 221114 413111 241112 134111 "
	"111242 121142 121241 114212 124112 124211 411212 421112 421211 212141 "
	"214121 412121 111143 111341 131141 114113 114311 411113 411311 113141 "
	"114131 311141 411131 211412 211214 211232 2331112"
).split()


def code128b_values(text):
	"""Code128B 符号值序列 [StartB, 数据..., 校验, Stop]；仅可打印 ASCII。"""
	if not text:
		raise ValueError("一维码内容不能为空")
	values = [104]
	for ch in str(text):
		code = ord(ch)
		if not 32 <= code <= 126:
			raise ValueError(f"Code128B 只支持可打印 ASCII，非法字符：{ch!r}")
		values.append(code - 32)
	checksum = (values[0] + sum(v * i for i, v in enumerate(values[1:], start=1))) % 103
	values.extend([checksum, 106])
	return values


def code128_svg(text, module=2, height=48, show_text=True):
	"""生成 Code128 SVG 字符串（静区 10 模块）。"""
	values = code128b_values(text)
	quiet = 10 * module
	x = quiet
	rects = []
	for value in values:
		for i, digit in enumerate(_CODE128_WIDTHS[value]):
			w = int(digit) * module
			if i % 2 == 0:
				rects.append(f'<rect x="{x}" y="0" width="{w}" height="{height}" fill="#000"/>')
			x += w
	total_w = x + quiet
	text_h = 14 if show_text else 0
	label = (
		f'<text x="{total_w / 2}" y="{height + 12}" font-size="11" text-anchor="middle" '
		f'font-family="monospace">{html.escape(str(text))}</text>'
		if show_text
		else ""
	)
	return (
		f'<svg xmlns="http://www.w3.org/2000/svg" width="{total_w}" height="{height + text_h}" '
		f'viewBox="0 0 {total_w} {height + text_h}"><rect width="100%" height="100%" fill="#fff"/>'
		+ "".join(rects)
		+ label
		+ "</svg>"
	)


def qr_svg(text, scale=4, error_level="Q", margin=2):
	"""二维码 SVG：优先 Frappe 已带 PyQRCode；缺失返回 (None, 原因)，不伪造。

	error_level 纠错等级 L/M/Q/H（借 yudao qrcode 组件 props 思路，
	标签耐磨损默认 Q）；margin 静区模块数。
	"""
	if not text:
		return None, "二维码内容为空"
	level = str(error_level or "Q").upper()
	if level not in ("L", "M", "Q", "H"):
		return None, f"纠错等级须为 L/M/Q/H，收到 {error_level}"
	try:
		import pyqrcode
	except ImportError:
		return None, "服务端未安装 PyQRCode（Frappe 依赖，部署环境应有），预览降级占位"
	try:
		qr = pyqrcode.create(str(text), error=level)
	except Exception as exc:  # 内容过长等：明示，不降级伪造
		return None, f"二维码内容超出容量（纠错 {level}）：{exc}"
	# pyqrcode code 为 0/1 行列
	rows = qr.code
	n = len(rows)
	quiet = max(0, int(margin or 0))
	size = (n + quiet * 2) * scale
	rects = []
	for r, row in enumerate(rows):
		for c, cell in enumerate(row):
			if cell:
				rects.append(
					f'<rect x="{(c + quiet) * scale}" y="{(r + quiet) * scale}" '
					f'width="{scale}" height="{scale}" fill="#000"/>'
				)
	svg = (
		f'<svg xmlns="http://www.w3.org/2000/svg" width="{size}" height="{size}" '
		f'viewBox="0 0 {size} {size}"><rect width="100%" height="100%" fill="#fff"/>'
		+ "".join(rects)
		+ "</svg>"
	)
	return svg, ""


# ---------------------------------------------------------------- 预览 HTML


def preview_html(label):
	"""服务端预览 HTML（内嵌 SVG），尺寸按 mm 等比缩放显示。"""
	barcode_svg = ""
	if label.get("barcode"):
		try:
			barcode_svg = code128_svg(label["barcode"], module=2, height=44)
		except ValueError as exc:
			barcode_svg = f'<div style="color:#c00">一维码不可生成：{html.escape(str(exc))}</div>'
	qr_block = ""
	if label.get("qr"):
		svg, err = qr_svg(label["qr"], scale=3)
		qr_block = svg or (
			'<div style="border:1px dashed #999;padding:8px;color:#666">二维码预览占位：'
			f'{html.escape(err)}<br>{html.escape(label["qr"])}</div>'
		)
	rows = "".join(
		f'<div><span style="color:#666">{html.escape(l["label"])}：</span>{html.escape(l["value"])}</div>'
		for l in label["lines"]
	)
	return (
		f'<div class="panhub-label-preview" style="width:{label["width_mm"] * 3}px;'
		f'min-height:{label["height_mm"] * 3}px;border:1px solid #333;padding:8px;'
		f'font-family:sans-serif;background:#fff;color:#000">'
		f'<div style="font-weight:bold;border-bottom:1px solid #333;padding-bottom:4px">'
		f'{html.escape(label["title"])}'
		+ (f' · {html.escape(label["material_type"])}' if label["material_type"] else "")
		+ f' <span style="float:right;color:#666">{label["size_label"]}</span></div>'
		+ rows
		+ (f'<div style="margin-top:6px">{barcode_svg}</div>' if barcode_svg else "")
		+ (f'<div style="margin-top:6px">{qr_block}</div>' if qr_block else "")
		+ "</div>"
	)


# ---------------------------------------------------------------- 原始指令


def _clean_cmd_text(text):
	"""指令内文本：去掉引号/换行等会破坏指令的字符。"""
	return str(text or "").replace('"', "'").replace("\r", " ").replace("\n", " ")


def build_tspl(label, copies=1, dpi=203):
	"""TSPL 原始指令 bytes（中文按 GB18030 编码，常见国产标签机字库口径）。

	布局：标题 → 字段行 → Code128（BARCODE 原生）→ 二维码（QRCODE 原生）。
	坐标按 dpi 换算点数；真机字库/偏移须实测校准（未验项）。
	"""
	copies = max(1, int(copies or 1))
	dots_per_mm = dpi / 25.4
	x = int(3 * dots_per_mm)
	y = int(2 * dots_per_mm)
	line_h = int((4.5 if label["font_scale"] == 1 else 6) * dots_per_mm)
	font = "TSS24.BF2" if label["font_scale"] == 1 else "TSS32.BF2"
	lines = [
		f'SIZE {label["width_mm"]} mm,{label["height_mm"]} mm',
		"GAP 2 mm,0 mm",
		"DIRECTION 1",
		"CLS",
		f'TEXT {x},{y},"{font}",0,1,1,"{_clean_cmd_text(label["title"])}"',
	]
	y += line_h
	for line in label["lines"]:
		text = _clean_cmd_text(f'{line["label"]}：{line["value"]}')
		lines.append(f'TEXT {x},{y},"{font}",0,1,1,"{text}"')
		y += line_h
	if label.get("barcode"):
		bar_h = int(10 * dots_per_mm)
		lines.append(
			f'BARCODE {x},{y},"128",{bar_h},1,0,2,2,"{_clean_cmd_text(label["barcode"])}"'
		)
		y += bar_h + int(4 * dots_per_mm)
	if label.get("qr"):
		cell = 5 if label["width_mm"] >= 100 else 4
		lines.append(f'QRCODE {x},{y},M,{cell},A,0,"{_clean_cmd_text(label["qr"])}"')
	lines.append(f"PRINT {copies},1")
	return ("\r\n".join(lines) + "\r\n").encode("gb18030", errors="replace")


def build_escpos(label, copies=1):
	"""ESC/POS 原始指令 bytes（中文 GB18030；Code128 用 GS k 73，QR 用 GS ( k）。

	ESC/POS 多为小票机口径，标签尺寸仅作排版参考；真机须实测（未验项）。
	"""
	copies = max(1, int(copies or 1))
	out = bytearray()
	for _ in range(copies):
		out += b"\x1b@"  # 初始化
		out += b"\x1b\x61\x01"  # 居中
		out += b"\x1d!\x11"  # 倍高倍宽
		out += _clean_cmd_text(label["title"]).encode("gb18030", errors="replace") + b"\n"
		out += b"\x1d!\x00\x1b\x61\x00"  # 还原字号、左对齐
		for line in label["lines"]:
			text = _clean_cmd_text(f'{line["label"]}：{line["value"]}')
			out += text.encode("gb18030", errors="replace") + b"\n"
		if label.get("barcode"):
			data = label["barcode"].encode("ascii", errors="replace")
			out += b"\x1dH\x02"  # HRI 在条码下方
			out += b"\x1dh\x50"  # 条码高 80 点
			out += b"\x1dw\x02"  # 模块宽 2
			# GS k 73 n d1..dn：Code128，{B 前缀选 B 集
			payload = b"{B" + data
			out += b"\x1dk\x49" + bytes([len(payload)]) + payload + b"\n"
		if label.get("qr"):
			qr_data = label["qr"].encode("utf-8", errors="replace")
			out += b"\x1d(k\x04\x001A2\x00"  # 选 QR 模型 2
			out += b"\x1d(k\x03\x001C\x06"  # 模块大小 6
			out += b"\x1d(k\x03\x001E1"  # 纠错 M(49)
			store_len = len(qr_data) + 3
			out += b"\x1d(k" + bytes([store_len & 0xFF, (store_len >> 8) & 0xFF]) + b"1P0" + qr_data
			out += b"\x1d(k\x03\x001Q0\n"  # 打印 QR
		out += b"\n\n\x1dV\x00"  # 走纸切纸（无切刀机型忽略）
	return bytes(out)


def build_raw(label, command_set="TSPL", copies=1, dpi=203):
	command_set = (command_set or "TSPL").upper()
	if command_set == "TSPL":
		return build_tspl(label, copies=copies, dpi=dpi)
	if command_set in ("ESC-POS", "ESCPOS"):
		return build_escpos(label, copies=copies)
	raise ValueError(f"不支持的指令集：{command_set}（可选 TSPL/ESC-POS）")


# ---------------------------------------------------------------- 网口直发


def send_to_network_printer(ip, port, raw, timeout=5, socket_factory=None):
	"""网口（TCP 9100 类）直发原始指令。socket_factory 可注入便于单测。

	返回 {"ok": True, "bytes_sent": n}；失败抛 OSError（由 API 层记日志）。
	"""
	if not ip:
		raise ValueError("网口打印机未配置 IP")
	port = int(port or 9100)
	factory = socket_factory or (lambda: socket.socket(socket.AF_INET, socket.SOCK_STREAM))
	sock = factory()
	try:
		sock.settimeout(timeout)
		sock.connect((ip, port))
		sock.sendall(raw)
	finally:
		try:
			sock.close()
		except Exception:
			pass
	return {"ok": True, "bytes_sent": len(raw), "ip": ip, "port": port}


# ---------------------------------------------------------------- 打印计数


def summarize_print_logs(logs):
	"""打印日志计数汇总（纯函数）：总份数/成功/失败/按尺寸/按打印机。"""
	summary = {"total_jobs": 0, "total_copies": 0, "success_copies": 0, "failed_jobs": 0,
	           "by_size": {}, "by_printer": {}}
	for log in logs or []:
		copies = int(log.get("copies") or 0)
		summary["total_jobs"] += 1
		summary["total_copies"] += copies
		if log.get("result") == "成功":
			summary["success_copies"] += copies
		else:
			summary["failed_jobs"] += 1
		for key, field in (("by_size", "label_size"), ("by_printer", "printer")):
			name = log.get(field) or "未指定"
			summary[key][name] = summary[key].get(name, 0) + copies
	return summary

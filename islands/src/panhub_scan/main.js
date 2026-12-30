// Desk 侧全局扫码监听（磐枢仓储工作区页面 bundle 注入）。
// 连线扫码枪 / PDA 键盘输出模式：按扳机或物理扫描键即可，不弹相机。
// 扫到码 → pda_lookup 分类 → 存 sessionStorage 并跳条码标签页填入当前步骤。
// 只在磐枢页面加载（panhub-home / 标签页兜底），不干扰原生单据扫码字段。
import { attachScanWedge, beep } from "../shared/scan_wedge.js";

export const PENDING_SCAN_KEY = "panhub_pending_scan";

export function mount_scan_wedge() {
	if (window.__panhubScanWedge) return window.__panhubScanWedge;
	const handle = attachScanWedge({
		onScan: async (code) => {
			try {
				const r = await window.frappe.call(
					"erpnext.panhub_warehouse.pda_api.pda_lookup",
					{ code }
				);
				const d = r.message || {};
				if (!d.found) {
					beep(false);
					window.frappe.show_alert(
						{ message: `扫码未识别：${code}（${d.message || "未找到"}）`, indicator: "red" },
						5
					);
					return;
				}
				beep(true);
				sessionStorage.setItem(PENDING_SCAN_KEY, JSON.stringify(d));
				const label = { batch: "批次", item: "物料", warehouse: "库位" }[d.code_type] || "";
				window.frappe.show_alert(
					{ message: `已扫${label}：${code}，带入条码标签页`, indicator: "green" },
					3
				);
				if (window.frappe.get_route_str() !== "panhub-label") {
					window.frappe.set_route("panhub-label");
				}
			} catch (e) {
				beep(false);
				window.frappe.show_alert({ message: `扫码查询失败：${e.message || e}`, indicator: "red" }, 5);
			}
		},
		onDuplicate: (code) => {
			window.frappe.show_alert({ message: `重复扫码（冷却中）：${code}`, indicator: "orange" }, 2);
		},
	});
	window.__panhubScanWedge = handle;
	return handle;
}

window.panhub = window.panhub || {};
window.panhub.mount_scan_wedge = mount_scan_wedge;

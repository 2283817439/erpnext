// Frappe 资产构建入口：把 islands/ 下的 frappe-ui island 打进 Desk。
// 构建：bench build --app erpnext（产物 panhub_home.bundle.js 供 Desk Page frappe.require）。
import "../../../islands/src/panhub_home/main.js";

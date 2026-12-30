// Frappe 资产构建入口：条码标签 island 打进 Desk。
// 构建：bench build --app erpnext（产物 panhub_label.bundle.js 供 Desk Page frappe.require）。
// JsBarcode：Frappe package.json 已带 jsbarcode，Barcode128 组件优先 window.JsBarcode、
// 否则动态 import("jsbarcode")，构建解析依赖仓内已有该包（未验构建，见回报未验项）。
import "../../../islands/src/panhub_label/main.js";

// frappe-ui island 入口：条码标签页。由 erpnext/public/js/panhub_label.bundle.js 引入构建，
// Desk Page（panhub-label）在 on_page_load 时调用 mount_label 挂载。
import { createApp } from "vue";
import PanhubLabel from "./PanhubLabel.vue";

export function mount_label(el) {
	createApp(PanhubLabel).mount(el);
}

window.panhub = window.panhub || {};
window.panhub.mount_label = mount_label;

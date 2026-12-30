// frappe-ui island 入口：由 erpnext/public/js/panhub_home.bundle.js 引入构建，
// Desk Page（panhub-home）在 on_page_load 时调用 mount_home 挂载。
import { createApp } from "vue";
import PanhubHome from "./PanhubHome.vue";

export function mount_home(el) {
	createApp(PanhubHome).mount(el);
}

window.panhub = window.panhub || {};
window.panhub.mount_home = mount_home;

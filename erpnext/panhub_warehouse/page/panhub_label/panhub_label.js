// 磐枢仓储 Desk Page：条码标签，挂载 frappe-ui island（A 路线），Desk 作兜底。
// island 构建产物由 Frappe 资产构建从 erpnext/public/js/panhub_label.bundle.js 生成。
frappe.pages["panhub-label"].on_page_load = function (wrapper) {
	const page = frappe.ui.make_app_page({
		parent: wrapper,
		title: "条码标签",
		single_column: true,
	});

	const $mount = $('<div id="panhub-label-island"></div>').appendTo(page.main);

	frappe
		.require("panhub_label.bundle.js")
		.then(() => {
			if (window.panhub && window.panhub.mount_label) {
				window.panhub.mount_label($mount[0]);
			} else {
				render_fallback($mount);
			}
		})
		.catch(() => render_fallback($mount));
};

// Desk 兜底：island 未构建/加载失败时明示，并给 Desk 原生入口，不假数据。
// 兜底时同样挂全局扫码监听（island 在场时由 island 自带监听，不重复挂）。
function render_fallback($mount) {
	frappe
		.require("panhub_scan_wedge.bundle.js")
		.then(() => window.panhub && window.panhub.mount_scan_wedge && window.panhub.mount_scan_wedge())
		.catch(() => {});
	$mount.html(
		'<div class="alert alert-warning">frappe-ui island 未加载（需 bench build 后生效）。</div>' +
			'<p>Desk 兜底入口：' +
			'<a href="/app/panhub-printer">打印机档案</a> · ' +
			'<a href="/app/panhub-label-settings">标签设置</a> · ' +
			'<a href="/app/panhub-label-print-log">标签打印日志</a></p>' +
			'<p class="text-muted">标签预览/打印接口：erpnext.panhub_warehouse.label_api（preview / get_raw / print_network）。</p>'
	);
}

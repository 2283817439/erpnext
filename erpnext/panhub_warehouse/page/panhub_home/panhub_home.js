// 磐枢仓储 Desk Page：挂载 frappe-ui island（A 路线），Desk 作兜底。
// island 构建产物由 Frappe 资产构建从 erpnext/public/js/panhub_home.bundle.js 生成。
frappe.pages["panhub-home"].on_page_load = function (wrapper) {
	const page = frappe.ui.make_app_page({
		parent: wrapper,
		title: "磐枢仓储",
		single_column: true,
	});

	const $mount = $('<div id="panhub-home-island"></div>').appendTo(page.main);

	frappe
		.require("panhub_home.bundle.js")
		.then(() => {
			if (window.panhub && window.panhub.mount_home) {
				window.panhub.mount_home($mount[0]);
			} else {
				render_fallback($mount);
			}
		})
		.catch(() => render_fallback($mount));
};

// Desk 兜底：island 未构建/加载失败时，直接调真实接口显示状态，不假数据。
function render_fallback($mount) {
	$mount.html('<div class="text-muted">正在加载模块状态…</div>');
	frappe.call({
		method: "erpnext.panhub_warehouse.api.ping",
		callback(r) {
			const d = r.message || {};
			const rows = (d.features || [])
				.map(
					(f) =>
						`<tr><td>${frappe.utils.escape_html(f.label)}</td>` +
						`<td>${f.status === "not_implemented" ? "未实现（占位）" : frappe.utils.escape_html(f.status)}</td></tr>`
				)
				.join("");
			$mount.html(
				`<div class="alert alert-warning">frappe-ui island 未加载，以下为 Desk 兜底显示。</div>` +
					`<p>模块：${frappe.utils.escape_html(d.module_label || "")} v${frappe.utils.escape_html(d.module_version || "")}` +
					` · ERPNext ${frappe.utils.escape_html(d.erpnext_version || "未知")}</p>` +
					`<table class="table table-bordered"><thead><tr><th>功能</th><th>状态</th></tr></thead><tbody>${rows}</tbody></table>`
			);
		},
		error() {
			$mount.html('<div class="alert alert-danger">接口 erpnext.panhub_warehouse.api.ping 调用失败。</div>');
		},
	});
}

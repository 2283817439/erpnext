<template>
	<div class="panhub-home">
		<h3>磐枢仓储</h3>
		<p v-if="loading" class="text-muted">正在加载模块状态…</p>
		<div v-else-if="error" class="alert alert-danger">{{ error }}</div>
		<template v-else-if="status">
			<p>
				模块：{{ status.module_label }}（{{ status.module }}）v{{ status.module_version }}
				· ERPNext {{ status.erpnext_version || "未知" }}
				· Frappe {{ status.frappe_version || "未知" }}
				· 当前用户 {{ status.user || "未知" }}
			</p>
			<table class="table table-bordered">
				<thead>
					<tr><th>第一期闭环功能</th><th>状态</th></tr>
				</thead>
				<tbody>
					<tr v-for="f in status.features" :key="f.key">
						<td>{{ f.label }}</td>
						<td>{{ f.status === "not_implemented" ? "未实现（占位）" : f.status }}</td>
					</tr>
				</tbody>
			</table>
			<p class="text-muted">收货建托 → 标签 → 入库 → FIFO 领料，逐项实现后在此页点亮。</p>
		</template>
	</div>
</template>

<script setup>
import { onMounted, ref } from "vue";

const loading = ref(true);
const error = ref("");
const status = ref(null);

onMounted(async () => {
	try {
		// Desk 内优先走 frappe.call（带 CSRF/会话）；独立预览时走同源接口。
		if (window.frappe && window.frappe.call) {
			const r = await window.frappe.call("erpnext.panhub_warehouse.api.ping");
			status.value = r.message;
		} else {
			const res = await fetch("/api/method/erpnext.panhub_warehouse.api.ping", {
				headers: { Accept: "application/json" },
			});
			if (!res.ok) throw new Error(`HTTP ${res.status}`);
			status.value = (await res.json()).message;
		}
	} catch (e) {
		error.value = `接口 erpnext.panhub_warehouse.api.ping 调用失败：${e.message || e}`;
	} finally {
		loading.value = false;
	}
});
</script>

<style scoped>
.panhub-home {
	padding: 1rem;
}
</style>

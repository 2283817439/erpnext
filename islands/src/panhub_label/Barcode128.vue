<template>
	<!-- 一维码 Code128 预览：用 Frappe 已带 JsBarcode（package.json jsbarcode，
	     Desk Barcode 控件在用）。加载方式：window.JsBarcode（Desk 全局）优先；
	     无全局时动态 import("jsbarcode")——需构建时能解析该依赖（frappe 仓内已有）。
	     两者皆无时明示降级，服务端预览 HTML 里另有自写编码器的 SVG 兜底。 -->
	<div class="panhub-barcode">
		<svg ref="svgEl"></svg>
		<div v-if="error" class="text-muted">{{ error }}：{{ text }}</div>
	</div>
</template>

<script setup>
import { onMounted, ref, watch } from "vue";

const props = defineProps({ text: { type: String, default: "" } });
const svgEl = ref(null);
const error = ref("");

async function render() {
	error.value = "";
	if (!props.text || !svgEl.value) return;
	try {
		let JsBarcode = window.JsBarcode;
		if (!JsBarcode) {
			const mod = await import("jsbarcode");
			JsBarcode = mod.default || mod;
		}
		JsBarcode(svgEl.value, props.text, {
			format: "CODE128",
			width: 2,
			height: 48,
			displayValue: true,
			margin: 4,
		});
	} catch (e) {
		error.value = "JsBarcode 未加载，一维码预览降级（打印仍走打印机原生指令）";
	}
}

onMounted(render);
watch(() => props.text, render);
</script>

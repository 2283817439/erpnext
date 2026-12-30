<template>
	<!-- 一维码预览组件（借 yudao barcode 组件的 props/done/expose 思路新写，
	     不抄代码，来源登记见 docs/borrowing-map.md）。
	     渲染：Frappe 已带 JsBarcode（Desk Barcode 控件在用），window 全局优先，
	     无全局时动态 import("jsbarcode")；两者皆无明示降级并 emit error，
	     服务端预览 HTML 另有自写 Code128 编码器 SVG 兜底。 -->
	<div class="panhub-barcode" :style="{ maxWidth: width ? width + 'px' : '100%' }">
		<svg v-show="!error && content" ref="svgEl" role="img" :aria-label="'一维码 ' + content"></svg>
		<div v-if="error" class="panhub-barcode-error">{{ error }}：{{ content }}</div>
		<div v-else-if="!content" class="panhub-barcode-empty">无一维码内容</div>
		<div v-if="disabled" class="panhub-barcode-void">{{ disabledText }}</div>
	</div>
</template>

<script setup>
import { onBeforeUnmount, onMounted, ref, watch } from "vue";

const props = defineProps({
	// 内容：content 为主名，text 兼容旧调用
	content: { type: String, default: "" },
	text: { type: String, default: "" },
	// 码制集中映射（借 yudao types 思路）：未知码制直接报错，不静默回退
	format: { type: String, default: "CODE128" },
	width: { type: Number, default: 320 },
	height: { type: Number, default: 64 },
	moduleWidth: { type: Number, default: 2 },
	margin: { type: Number, default: 8 },
	lineColor: { type: String, default: "#000000" },
	background: { type: String, default: "#ffffff" },
	displayValue: { type: Boolean, default: true },
	fontSize: { type: Number, default: 14 },
	disabled: { type: Boolean, default: false },
	disabledText: { type: String, default: "已作废" },
});

const emit = defineEmits(["done", "error"]);
const svgEl = ref(null);
const error = ref("");
let renderId = 0;

const FORMATS = { CODE128: "CODE128", CODE39: "CODE39", EAN13: "EAN13", UPC: "UPC" };
const content = ref("");

async function render() {
	const id = ++renderId;
	content.value = props.content || props.text || "";
	error.value = "";
	if (!content.value) {
		if (svgEl.value) svgEl.value.innerHTML = "";
		return;
	}
	const format = FORMATS[String(props.format).toUpperCase()];
	if (!format) {
		error.value = `不支持的码制 ${props.format}`;
		emit("error", new Error(error.value));
		return;
	}
	try {
		let JsBarcode = window.JsBarcode;
		if (!JsBarcode) {
			const mod = await import("jsbarcode");
			JsBarcode = mod.default || mod;
		}
		if (id !== renderId || !svgEl.value) return; // 旧渲染作废，不盖新图
		JsBarcode(svgEl.value, content.value, {
			format,
			width: props.moduleWidth,
			height: props.height,
			displayValue: props.displayValue,
			margin: props.margin,
			lineColor: props.lineColor,
			background: props.background,
			fontSize: props.fontSize,
		});
		emit("done", { content: content.value, format });
	} catch (e) {
		if (id !== renderId) return;
		error.value = "一维码生成失败（JsBarcode 未加载或内容不合码制）";
		emit("error", e);
	}
}

function svgToPngDataUrl(scale = 3) {
	return new Promise((resolve, reject) => {
		if (!svgEl.value || error.value || !content.value) {
			reject(new Error("一维码尚未生成，不能导出"));
			return;
		}
		const xml = new XMLSerializer().serializeToString(svgEl.value);
		const img = new Image();
		img.onload = () => {
			const canvas = document.createElement("canvas");
			canvas.width = img.width * scale;
			canvas.height = img.height * scale;
			const ctx = canvas.getContext("2d");
			ctx.fillStyle = props.background;
			ctx.fillRect(0, 0, canvas.width, canvas.height);
			ctx.drawImage(img, 0, 0, canvas.width, canvas.height);
			resolve(canvas.toDataURL("image/png"));
		};
		img.onerror = reject;
		img.src = "data:image/svg+xml;charset=utf-8," + encodeURIComponent(xml);
	});
}

async function downloadPng(filename) {
	const url = await svgToPngDataUrl();
	const a = document.createElement("a");
	a.href = url;
	a.download = filename || `barcode-${content.value}.png`;
	a.click();
	return url;
}

defineExpose({ downloadPng, getImageBase64: svgToPngDataUrl, render });

onMounted(render);
onBeforeUnmount(() => { renderId++; });
watch(
	() => [props.content, props.text, props.format, props.height, props.moduleWidth,
		props.margin, props.lineColor, props.background, props.displayValue, props.fontSize],
	render,
);
</script>

<style scoped>
.panhub-barcode { position: relative; }
.panhub-barcode svg { max-width: 100%; height: auto; }
.panhub-barcode-error { color: #b00020; word-break: break-all; }
.panhub-barcode-empty { color: #888; border: 1px dashed #bbb; padding: 8px; }
.panhub-barcode-void { position: absolute; inset: 0; display: flex; align-items: center;
	justify-content: center; background: rgba(255,255,255,.82); color: #b00020;
	font-weight: 700; letter-spacing: .3em; }
</style>

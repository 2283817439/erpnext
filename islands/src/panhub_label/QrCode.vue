<template>
	<!-- 二维码预览组件（借 yudao qrcode 组件的 props/竞态/作废遮罩思路新写，
	     不抄代码，来源登记见 docs/borrowing-map.md）。
	     渲染：优先父组件传入的服务端 SVG；无 SVG 时调服务端 qr_preview
	     按纠错等级生成（PyQRCode）。失败明示并 emit error，不伪造图案。 -->
	<div class="panhub-qr" :style="{ width: size + 'px', height: size + 'px' }">
		<div v-if="svgHtml" class="panhub-qr-svg" v-html="svgHtml" role="img" :aria-label="'二维码 ' + text"></div>
		<div v-else-if="error" class="panhub-qr-error">{{ error }}<br />{{ text }}</div>
		<div v-else-if="!text" class="panhub-qr-empty">无二维码内容</div>
		<div v-else class="panhub-qr-empty">二维码生成中…</div>
		<div v-if="disabled" class="panhub-qr-void">{{ disabledText }}</div>
	</div>
</template>

<script setup>
import { onBeforeUnmount, onMounted, ref, watch } from "vue";

const props = defineProps({
	text: { type: String, default: "" },
	svg: { type: String, default: "" },
	size: { type: Number, default: 128 },
	// 纠错等级 L/M/Q/H：标签耐磨损默认 Q，内容过长服务端会报错明示
	errorCorrectionLevel: { type: String, default: "Q" },
	margin: { type: Number, default: 2 },
	darkColor: { type: String, default: "#000000" },
	lightColor: { type: String, default: "#ffffff" },
	disabled: { type: Boolean, default: false },
	disabledText: { type: String, default: "已作废" },
});

const emit = defineEmits(["done", "error"]);
const svgHtml = ref("");
const error = ref("");
let renderId = 0;

async function render() {
	const id = ++renderId;
	error.value = "";
	if (props.svg) {
		svgHtml.value = props.svg;
		emit("done", { text: props.text });
		return;
	}
	if (!props.text) {
		svgHtml.value = "";
		return;
	}
	try {
		let message;
		if (window.frappe && window.frappe.call) {
			const r = await window.frappe.call(
				"erpnext.panhub_warehouse.label_api.qr_preview",
				{ text: props.text, error_level: props.errorCorrectionLevel, margin: props.margin },
			);
			message = r.message;
		} else {
			const res = await fetch("/api/method/erpnext.panhub_warehouse.label_api.qr_preview", {
				method: "POST",
				headers: { "Content-Type": "application/json", Accept: "application/json" },
				body: JSON.stringify({
					text: props.text,
					error_level: props.errorCorrectionLevel,
					margin: props.margin,
				}),
			});
			if (!res.ok) throw new Error(`HTTP ${res.status}`);
			message = (await res.json()).message;
		}
		if (id !== renderId) return; // 旧请求作废，不盖新图
		if (!message || !message.svg) throw new Error((message && message.error) || "服务端未返回二维码");
		svgHtml.value = message.svg;
		emit("done", { text: props.text });
	} catch (e) {
		if (id !== renderId) return;
		svgHtml.value = "";
		error.value = `二维码生成失败：${e.message || e}`;
		emit("error", e);
	}
}

function svgToPngDataUrl(scale = 4) {
	return new Promise((resolve, reject) => {
		if (!svgHtml.value) {
			reject(new Error("二维码尚未生成，不能导出"));
			return;
		}
		const img = new Image();
		img.onload = () => {
			const canvas = document.createElement("canvas");
			canvas.width = props.size * scale;
			canvas.height = props.size * scale;
			const ctx = canvas.getContext("2d");
			ctx.fillStyle = props.lightColor;
			ctx.fillRect(0, 0, canvas.width, canvas.height);
			ctx.imageSmoothingEnabled = false;
			ctx.drawImage(img, 0, 0, canvas.width, canvas.height);
			resolve(canvas.toDataURL("image/png"));
		};
		img.onerror = reject;
		img.src = "data:image/svg+xml;charset=utf-8," + encodeURIComponent(svgHtml.value);
	});
}

async function downloadPng(filename) {
	const url = await svgToPngDataUrl();
	const a = document.createElement("a");
	a.href = url;
	a.download = filename || `qrcode-${props.text}.png`;
	a.click();
	return url;
}

defineExpose({ downloadPng, getImageBase64: svgToPngDataUrl, render });

onMounted(render);
onBeforeUnmount(() => { renderId++; });
watch(
	() => [props.text, props.svg, props.errorCorrectionLevel, props.margin],
	render,
);
</script>

<style scoped>
.panhub-qr { position: relative; }
.panhub-qr-svg :deep(svg) { width: 100%; height: 100%; display: block; }
.panhub-qr-error { color: #b00020; word-break: break-all; }
.panhub-qr-empty { color: #888; border: 1px dashed #bbb; padding: 8px; height: 100%; }
.panhub-qr-void { position: absolute; inset: 0; display: flex; align-items: center;
	justify-content: center; background: rgba(255,255,255,.82); color: #b00020;
	font-weight: 700; letter-spacing: .3em; }
</style>

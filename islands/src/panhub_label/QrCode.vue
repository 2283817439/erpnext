<template>
	<!-- 二维码组件（借 yudao 组件化思路新写，不抄代码）：
	     优先渲染服务端 PyQRCode 生成的 SVG；无 SVG 时明示占位，不伪造图案。
	     如需纯前端生成，后续在仓 package.json 钉版引入 qrcode 后在此组件内 canvas 绘制。 -->
	<div class="panhub-qr">
		<div v-if="svg" v-html="svg"></div>
		<div v-else class="panhub-qr-placeholder">
			二维码预览占位（服务端未返回 SVG）<br />{{ text }}
		</div>
	</div>
</template>

<script setup>
defineProps({
	text: { type: String, default: "" },
	svg: { type: String, default: "" },
	size: { type: Number, default: 96 },
});
</script>

<style scoped>
.panhub-qr-placeholder {
	border: 1px dashed #999;
	color: #666;
	padding: 8px;
	word-break: break-all;
}
</style>

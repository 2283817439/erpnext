// 网页扫码监听纯逻辑测试：node --test scan_wedge.test.mjs
import assert from "node:assert/strict";
import test from "node:test";
import { createScanDetector } from "./scan_wedge.js";

function type(det, text, startAt, intervalMs, opts) {
	let out = null;
	[...text].forEach((ch, i) => {
		out = det.feed(ch, startAt + i * intervalMs, opts) || out;
	});
	return out;
}

test("扫码枪快速输入+回车触发", () => {
	const det = createScanDetector();
	type(det, "6901234567890", 0, 8); // 枪速 ~8ms/字
	assert.deepEqual(det.feed("Enter", 120), { type: "scan", code: "6901234567890" });
});

test("慢速打字不误触", () => {
	const det = createScanDetector();
	type(det, "hello world", 0, 180); // 人手 ~180ms/字
	assert.equal(det.feed("Enter", 3000), null);
});

test("输入框里慢速打字不拦截，快速扫码仍识别", () => {
	const det = createScanDetector();
	type(det, "search", 0, 200, { inEditable: true });
	assert.equal(det.feed("Enter", 2000, { inEditable: true }), null);
	type(det, "BATCH-001", 3000, 6, { inEditable: true });
	assert.deepEqual(det.feed("Enter", 3100, { inEditable: true }), {
		type: "scan",
		code: "BATCH-001",
	});
});

test("同码冷却期内重复扫报 duplicate，冷却后可再扫", () => {
	const det = createScanDetector({ cooldownMs: 800 });
	type(det, "CODE128", 0, 8);
	assert.equal(det.feed("Enter", 100).type, "scan");
	type(det, "CODE128", 200, 8);
	assert.equal(det.feed("Enter", 300).type, "duplicate");
	type(det, "CODE128", 1200, 8);
	assert.equal(det.feed("Enter", 1300).type, "scan");
});

test("太短不触发，Tab 后缀可触发", () => {
	const det = createScanDetector({ minLength: 4 });
	type(det, "AB1", 0, 8);
	assert.equal(det.feed("Enter", 50), null);
	type(det, "WH-01", 100, 8);
	assert.deepEqual(det.feed("Tab", 200), { type: "scan", code: "WH-01" });
});

test("阈值可调：放宽间隔后中速串可识别", () => {
	const det = createScanDetector();
	det.setMaxIntervalMs(120);
	type(det, "ITEM-42", 0, 90);
	assert.equal(det.feed("Enter", 800).type, "scan");
});

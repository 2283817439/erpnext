// 网页全局扫码监听（键盘楔子）：超市连线扫码枪 / PDA 物理键键盘输出模式。
//
// 原理：扫码枪是 HID 键盘，整串码在几十毫秒内逐字敲入并以回车结尾；
// 人手打字间隔大得多。按击键间隔识别快速串，慢速打字不拦截、不抢输入框。
// 纯逻辑无 DOM 依赖，Node 可测（scan_wedge.test.mjs）。

export const DEFAULTS = {
	maxIntervalMs: 50, // 相邻击键最大间隔，超过视为人手输入（可调）
	minLength: 4, // 最短码长，短于此不触发
	cooldownMs: 800, // 同码冷却，防枪口停留重复触发
	terminators: ["Enter", "Tab"], // 扫码枪后缀（出厂默认回车）
};

export function createScanDetector(opts = {}) {
	const cfg = { ...DEFAULTS, ...opts };
	let buffer = [];
	let lastAt = null;
	let lastCode = "";
	let lastFiredAt = -Infinity;

	function reset() {
		buffer = [];
		lastAt = null;
	}

	// 喂一个按键。返回 null 或 { type: "scan"|"duplicate", code }。
	// inEditable: 焦点在输入框/文本域/可编辑区。慢速输入直接放行；
	// 快速串即使在输入框里也识别（枪扫时光标常停在搜索框），
	// 调用方收到 scan 后应清空该输入框里被枪敲入的残字。
	function feed(key, at, { inEditable = false } = {}) {
		if (cfg.terminators.includes(key)) {
			const code = buffer.join("");
			const fast = buffer.length >= cfg.minLength;
			reset();
			if (!fast) return null;
			if (code === lastCode && at - lastFiredAt < cfg.cooldownMs) {
				return { type: "duplicate", code };
			}
			lastCode = code;
			lastFiredAt = at;
			return { type: "scan", code };
		}
		if (typeof key !== "string" || key.length !== 1) {
			// 功能键/方向键等打断串
			reset();
			return null;
		}
		if (lastAt !== null && at - lastAt > cfg.maxIntervalMs) {
			// 间隔过大：前面是人手打字，丢弃旧串，从当前字重新计
			buffer = [];
		}
		buffer.push(key);
		lastAt = at;
		return null;
	}

	return {
		feed,
		reset,
		setMaxIntervalMs(ms) {
			if (Number.isFinite(ms) && ms > 0) cfg.maxIntervalMs = ms;
		},
		get config() {
			return { ...cfg };
		},
		get pendingLength() {
			return buffer.length;
		},
	};
}

function isEditableTarget(el) {
	if (!el) return false;
	const tag = (el.tagName || "").toUpperCase();
	return tag === "INPUT" || tag === "TEXTAREA" || tag === "SELECT" || el.isContentEditable === true;
}

// 提示音：成功高音短、失败低音长（WebAudio，无音频文件依赖）。
let audioCtx = null;
export function beep(ok = true) {
	try {
		audioCtx = audioCtx || new (window.AudioContext || window.webkitAudioContext)();
		const osc = audioCtx.createOscillator();
		const gain = audioCtx.createGain();
		osc.frequency.value = ok ? 1568 : 392;
		gain.gain.value = 0.08;
		osc.connect(gain).connect(audioCtx.destination);
		osc.start();
		osc.stop(audioCtx.currentTime + (ok ? 0.09 : 0.28));
	} catch (e) {
		// 浏览器拦截自动播放等情况下静默，视觉反馈兜底
	}
}

// 在页面上挂全局监听。onScan(code, {target}) / onDuplicate(code)。
// 返回 detach()。同一页面重复挂载由调用方防重（window 标记）。
export function attachScanWedge({ onScan, onDuplicate, ...opts } = {}) {
	const detector = createScanDetector(opts);
	function handler(ev) {
		if (ev.metaKey || ev.ctrlKey || ev.altKey) return;
		const target = ev.target;
		const inEditable = isEditableTarget(target);
		// 快速串已成形（>=4 字且间隔达标）后，后续字符不再落入输入框
		if (inEditable && detector.pendingLength >= DEFAULTS.minLength && ev.key.length === 1) {
			ev.preventDefault();
		}
		const out = detector.feed(ev.key, performance.now(), { inEditable });
		if (!out) return;
		if (out.type === "scan") {
			ev.preventDefault();
			if (inEditable && target && "value" in target) {
				// 清掉枪敲进搜索框的残字，不留半截码
				target.value = "";
				target.dispatchEvent(new Event("input", { bubbles: true }));
			}
			onScan && onScan(out.code, { target });
		} else if (out.type === "duplicate") {
			ev.preventDefault();
			onDuplicate && onDuplicate(out.code);
		}
	}
	window.addEventListener("keydown", handler, true);
	return {
		detach() {
			window.removeEventListener("keydown", handler, true);
		},
		detector,
	};
}

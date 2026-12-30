# 借鉴映射表（借思路新写，不搬代码）

定版（2026-12-30）：按照 LBXScan、yudao 的 barcode/qrcode 组件、
GreaterWMS 的 PDA 页这些源代码，借思路新写。以下登记来源、借鉴点、
不借点与新写落点。所有代码均为本仓新写，未复制上游源码。

## 1. MxABC/LBXScan（MIT，iOS 扫码封装，master 7bd526d）

| 来源 | 借鉴点 | 新写落点 |
|---|---|---|
| `LBXScan/UI/LBXScanViewStyle.h` | 取景框做成样式预设：宽高比、遮罩、四角角标可配置；二维码近正方形、一维码宽扁框 | `pda/lib/widgets/scan_viewfinder.dart` 的 `ViewfinderStyle.qr/barcode`，按比例算尺寸 |
| `LBXScan/UI/LBXScanView.m` | 框外半透明遮罩、粗角标；启动中提示；扫描线动画随状态启停 | `ScanViewfinder` 遮罩+角标+扫描线，状态机 starting/scanning/success/paused/failed |
| `LBXScan/LBXNative/LBXScanNative.h` | 连续扫码显式开关；结果含内容/来源/时间；防重入闸门 | `ScannerService.emit` 统一入口、`ScanEvent` 模型、主页连续扫码开关 |
| Demo 底部栏 | 相册/闪光灯大按钮带文字 | 主页底部大按钮区：手动输入可用；闪光灯/相册因相机未接入明示禁用 |
| 权限四态处理 | 拒绝不留黑页，给出路 | 硬件未就绪时明示并保留楔子/手动输入兜底 |

不借：iOS 专有实现与过时 API、固定像素与 1920×1080 硬编码、品牌化预设素材、
相册只识二维码、连续扫码无去重、声震反馈未实现（本仓补齐：成功短震/失败长震+提示音）、
无手动输入兜底（本仓补齐）。

## 2. yudaocode/yudao-ui-admin-vue3 barcode/qrcode 组件（MIT，5a0cb874）

| 来源 | 借鉴点 | 新写落点 |
|---|---|---|
| `src/components/barcode/types.ts` | 码制映射表集中一处 | `Barcode128.vue` 的 `FORMATS`，补 CODE128，未知码制报错不静默回退 |
| `src/components/barcode/barcode.vue` | props 设计、done 事件、暴露取图方法 | `Barcode128.vue` props（尺寸/条宽/静区/颜色/显示文本）、`done/error`、`downloadPng/getImageBase64` |
| `src/components/qrcode/qrcode.vue` | 竞态代次、完整 watch、空内容清屏、失败 emit error、作废遮罩、超采样导出 | `QrCode.vue` renderId 作废旧渲染、watch 全 props、disabled 作废遮罩、PNG 4 倍超采样 |
| `src/components/qrcode/types.ts` | 纠错等级可配 | `errorCorrectionLevel` prop（默认 Q）→ 服务端 `label_api.qr_preview` → `label.qr_svg(error_level)` |

不借：两组件重复实现二维码且口径不一致（本仓一套 API）、写死条宽/边距/纠错、
options 整包透传库类型、px-only 无打印模型、空内容卡 loading/残留旧图/错误只 console、
Element Plus 耦合、无下载 PNG（本仓补齐两组件下载）。

## 3. GreaterWMS/GreaterWMS app/ PDA 页（app/LICENSE 实为 AGPL-3.0，只借思路）

| 来源 | 借鉴点 | 新写落点 |
|---|---|---|
| `app/src/pages/ScanAPP.vue` | 壳+全局扫码总线+子页订阅；码分类放服务端、前端只分发 | `ScannerService.events` 总线；服务端 `pda_lookup` 返回 `code_type`（batch/item/warehouse/unknown） |
| 同上 | 用事件序号/时间戳当触发器，同一码重扫可再触发 | `ScanEvent.seq` 单调递增 |
| `app/src/pages/dn/PickingList.vue`、`asn/AsnDetail.vue` | 待办列表、扫码过滤/定位、行上显示剩余量、扫码直达操作 | 主页已扫清单：同码累计计数、数量可改、整批确认提交 |
| `app/src/pages/inventory/HandCount.vue` | 内联改数+整批提交+二次确认 | 主页清单内联数量+整批确认弹窗 |
| 厂商广播分发（Zebra/SEUIC/iData） | 厂商适配层统一成一条扫码流 | 沿用 flutter_plugin_pda_scanner 适配层（`scanner_service.dart` 唯一 import 点） |

不借：整数件数模型（与公斤/批次/托盘冲突）、无扫码累计（本仓补逐扫累计）、
同码重扫被吞/无去重（本仓 800ms 冷却去重+明确提示）、提交无锁无幂等无离线
（本仓 client_ref 幂等+离线队列+批量提交逐条去重）、假成功与泛化 toast
（本仓异常原样展示、未命中标红保留条目）、无键盘楔子（本仓保留楔子兜底）、
每页复制样板的代码组织。

## 服务端补强（配合上表）

- `pda_api.pda_lookup`：服务端码分类（batch/item/warehouse/unknown）。
- `pda_api.pda_submit_batch`：连续扫码批量提交，逐条 client_ref 去重、
  同批重复只记第一条、单条失败不拖垮整批、逐条回报。
- `label_api.qr_preview`：二维码纠错等级/静区可调的预览生成。
- PDA 壳接口路径修正：`api.*` → `pda_api.*`（此前与服务端不一致）。

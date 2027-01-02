# 磐枢 PANHUB · PDA 安卓壳

ERPNext 稳定版 v16 二开（主仓 `2283817439/erpnext`，分支 `panhub-16`）的 PDA 配套壳，
位于仓内 `pda/` 目录。从头新写，不迁移任何旧系统代码。

功能骨架：

- 登录：服务器地址设置 + `POST /api/method/login` session（sid cookie），
  写请求带 `X-Frappe-CSRF-Token`（登录后取，取不到不带）。
- 扫码作业：硬件广播扫码（插件）+ 键盘楔子/手工输入兜底 → 查询物料/批次；未确认清单本地持久化，重启后可恢复。
- 蓝牙打印标签：取服务端标签原始指令 base64 → 解码 → SPP/BLE 原样写入。
- 离线队列：作业先入队（`client_ref` 幂等）再同步，断网留在队列重试。

> **真机未验明示**：本骨架在无 Flutter 的环境编写，未编译、未上真机。
> 广播扫码各机型（23 种广播、斑马 DataWedge、东集 SDK）、蓝牙 SPP/BLE 出纸、
> 与 8105 的登录/CSRF/查询联调，全部待 Windows 构建 + 真机验证（见下「未验项」）。
> 未接通的后端接口在代码里以 TODO 明示，不返回假数据、不本地拼假标签。

## 来源与许可证登记

| 组件 | 来源 | 许可证 | 用途 |
|---|---|---|---|
| `flutter_plugin_pda_scanner` | 用户 fork `2283817439/flutter_plugin_pda_scanner`（git 依赖，见 `pubspec.yaml`） | MIT | PDA 硬件扫码：23 种广播 + 斑马/东集 SDK |
| `http` / `shared_preferences` / `cupertino_icons` | pub.dev 官方生态包 | BSD-3-Clause 等（以各包为准） | HTTP、本地持久化、图标 |
| 本目录自有代码 | 磐枢二开新写 | 随主仓口径（ERPNext/Frappe 为 GPL-3.0，见仓根规划） | 壳本身 |
| 蓝牙原生通道 | 本目录 `MainActivity.kt` 自写（Android Bluetooth API） | 同上 | SPP/BLE 写原始指令，不引第三方蓝牙插件 |

插件 API 适配只在 `lib/services/scanner_service.dart` 一处
（`PdaUtils.init()` / `on(tag, callback)` / `off(tag)` / `isThisPDASupported()`）；
fork 若改了回调签名，只改该文件。fork 默认分支/目录结构以 fork 实际为准，
`pubspec.yaml` 的 git 依赖需要时补 `ref:` 钉版。

## 目录

```
pda/
├── pubspec.yaml / analysis_options.yaml
├── lib/
│   ├── main.dart                 # 入口：配置/队列/扫码初始化
│   ├── config/app_config.dart    # 服务器地址、session、打印机持久化
│   ├── services/
│   │   ├── erpnext_client.dart   # login session、查询、标签指令、作业提交
│   │   ├── offline_queue.dart    # client_ref 幂等离线队列
│   │   ├── scan_draft_store.dart # 未确认扫码清单持久化/恢复
│   │   ├── scanner_service.dart  # 扫码插件唯一适配层
│   │   └── bluetooth_printer.dart# 蓝牙 MethodChannel Dart 侧
│   └── pages/                    # 登录 / 扫码作业 / 设置
├── android/app/src/main/
│   ├── AndroidManifest.xml       # 权限模板（网络/蓝牙，明文 HTTP）
│   └── kotlin/com/panhub/pda/MainActivity.kt  # SPP/BLE 原生通道
└── test/                         # 离线队列与扫码草稿测试
```

`android/` 只有最小模板，不是完整 gradle 工程——用 `flutter create` 补全（下节）。

## Windows 构建步骤

前置：装 Flutter SDK（stable，含 Dart 3.3+）、Android Studio 或至少 Android SDK +
JDK 17，`flutter doctor` 无红色项；PDA/手机开启 USB 调试。

在仓根目录的 CMD 里（注意先 `cd` 到含 `pda\` 的仓目录）：

```bat
cd /d D:\erpnext
cd pda

rem 1) 先确认 pda\ 已提交/备份（flutter create 可能改动已有文件，事后用
rem    git status 核对，被覆盖的 lib\、pubspec.yaml、android 模板从仓里还原），
rem    再补全缺失的平台工程
flutter create --org com.panhub --project-name panhub_pda --platforms=android .

rem 2) 还原模板（flutter create 可能生成默认 MainActivity/Manifest）
rem    - android\app\src\main\AndroidManifest.xml 用本仓模板覆盖
rem    - android\app\src\main\kotlin\com\panhub\pda\MainActivity.kt 用本仓文件
rem      （create 生成的 MainActivity 若在别的包路径下，删掉，避免两个入口）
rem    - android\app\build.gradle(.kts) 里 namespace / applicationId 改 com.panhub.pda
rem    - minSdk：插件与蓝牙权限模型建议 >= 24（以插件 fork 要求为准）

rem 3) 拉依赖（含 fork 的 git 依赖，需要能访问 GitHub）
flutter pub get

rem 4) 静态检查 + 单元测试
flutter analyze
flutter test

rem 5) 真机调试（PDA 用 USB 连电脑）
flutter devices
flutter run

rem 6) 打包 APK
flutter build apk --release
rem 产物：build\app\outputs\flutter-apk\app-release.apk
```

首次构建最可能的两个卡点（骨架未编译，预先明示）：

1. `scanner_service.dart` 里 `PdaUtils.on` 的回调签名与 fork 实际不一致——
   按 fork README 改该文件一处。
2. 插件 fork 的 Android 构建配置（Kotlin/AGP/minSdk）与本机 Flutter 版本不匹配——
   按报错调整 `android/` 生成物，不要改插件源码硬凑，先记录版本组合。

## 与 8105 对接配置

- 服务端：ERPNext v16 稳定版，deploy 端口 8105（仓内 `deploy/`）。
- 真机与服务器同一局域网，登录页服务器地址填 `http://<服务器局域网IP>:8105`
  （如 `http://192.168.1.10:8105`）；模拟器用默认 `http://10.0.2.2:8105`。
  不要在真机填 `localhost`——那是 PDA 自己。
- 明文 HTTP 已在 Manifest 开 `usesCleartextTraffic`；上 HTTPS 后应关闭。
- 设置页「连通性自检」调已实现的
  `GET /api/method/erpnext.panhub_warehouse.api.ping`，先确认通再测业务。

### 接口契约（后端待实现，壳已按此调用）

后端目前只有 `ping`；以下三个 whitelist 在 `erpnext/panhub_warehouse/api.py`
实现后壳即接通，未实现时壳明示报错/回退，不假装成功：

| 接口 | 请求 | 期望 `message` | 未实现时壳行为 |
|---|---|---|---|
| `erpnext.panhub_warehouse.pda_api.pda_lookup` | POST `{code}` | 物料/批次信息 map（含 `item_code`、`batch_no` 等） | 回退原生 `GET /api/resource/Batch/<code>`、`Item/<code>`，来源明示 |
| `erpnext.panhub_warehouse.pda_api.label_raw` | POST `{code, size}`，size ∈ `40x30/60x40/100x60/100x130` | `{raw_base64, format}`，format 如 `tspl`/`escpos`/`zpl` | 打印报错明示，不本地拼标签 |
| `erpnext.panhub_warehouse.pda_api.pda_submit` | POST `{client_ref, type, code, ...}` | `{ok: true}`；重复 `client_ref` 返回 `{ok: true, duplicate: true}` | 作业留在离线队列，显示失败原因 |

幂等要求（服务端必须做）：`client_ref` 建唯一约束；同一 `client_ref` 重复提交
不重复记账、返回 `duplicate: true`，壳据此出队。壳侧 `client_ref` 入队时生成、
重试/重启不变，批量同步走 `pda_submit_batch` 逐条去重，只出队回报 ok 的条目；批量接口不可用时回退逐条保序。

## 两种扫码怎么选（PDA 壳插件 vs 网页键盘楔子）

| | PDA 壳 App（插件广播） | 网页全局监听（键盘楔子） |
|---|---|---|
| 设备 | 安卓 PDA，装本壳 | 电脑+连线扫码枪，或 PDA 浏览器 |
| PDA 扫描输出设置 | **广播模式**（Intent 广播） | **键盘模式 / 模拟键盘** |
| 操作 | 开壳 App，按物理扫描键红线扫 | 浏览器开 8105 磐枢仓储/条码标签页，直接扣扳机/按物理键 |
| 相机 | 不用 | 不用；**不要点原生 ERPNext 扫描图标，那是相机扫码** |
| 适用 | 现场连续作业、离线队列、蓝牙打印 | 桌面单据、标签页填物料/批次/库位 |

PDA 设置步骤（各品牌菜单名略异）：系统设置或扫描设置 App →
扫描输出/输出模式 → 用壳选「广播」，用网页选「键盘」；
后缀选回车（Enter）；码制打开 Code128 与二维码（二维扫描头才支持二维码）。
连线扫码枪：USB 插电脑免驱即键盘，设扫完自动回车，网页直接扫。

## 真机验证清单（未验项）

- [ ] Windows 上 `flutter pub get / analyze / test / build apk` 全过（记录 Flutter 版本）
- [ ] 登录 8105：sid cookie 提取、CSRF token 取法、写请求不被 CSRF 拦
- [ ] 扫码查询：`pda_lookup` 服务端分类（batch/item/warehouse/unknown）实测；箱码 GS1 解析待第一期闭环
- [ ] 广播扫码：手头 PDA 机型的广播 action/extra 是否在插件 23 种内；
      斑马 DataWedge 需在设备上配 Intent 输出；东集 SDK 机型单独验
- [ ] 键盘楔子：扫码枪切键盘模式时输入框聚焦 + 回车触发是否顺畅
- [ ] 蓝牙 SPP：配对标签机后出纸、指令集（TSPL/ESC-POS/ZPL）与纸型对齐
- [ ] 蓝牙 BLE：可写特征识别、MTU 分片、WRITE_NO_RESPONSE 节流是否丢字节
- [ ] 离线幂等：飞行模式确认作业 → 恢复网络同步 → 服务端只记一笔；
      同步中途杀 App 重开，队列仍在且 `client_ref` 不变
- [ ] Android 12+ 蓝牙运行时权限弹窗与拒绝后的提示路径

## 已知骨架取舍（TODO）

- sid 存 SharedPreferences，上线前迁安全存储；离线队列同理，量大迁 SQLite。
- 蓝牙只列已配对设备，不做扫描配对；先在系统蓝牙里配对标签机。
- 作业类型目前只有 `scan_confirm` 一种占位语义，收货/领料分步流程
  随后端第一期闭环（收货建托→标签→入库→FIFO 领料）再拆页面。

## 借鉴来源（借思路新写）

扫码页交互借 LBXScan（取景框/扫描线/底部大按钮/连续扫码）与
GreaterWMS PDA 页（扫码总线/清单累计/整批确认）的思路新写，
未复制其代码。映射表见仓根 `docs/borrowing-map.md`。
相机预览、相册识别、闪光灯未接入，界面明示禁用。

# 磐枢 PANHUB · ERPNext 二次开发规划（从零）

> 定版：2026-12-30 用户纠正「从头开始，不是继续了」。本规划与骨架全部新写，
> 不复用、不迁移任何旧系统（旧 PANHUB / Core / Self / Sork / cork / Odoo / Yudao）的代码与文档；
> 旧仓只作历史备份，与本线无关。设计要求以用户本轮定版为准。

## 1. 从零目标

- 主仓：`2283817439/erpnext`（frappe/erpnext 的 fork），业务功能直接开发进 fork 本身，
  不另建独立插件 app、不把旧系统迁进来。
- 基线：上游稳定线 version-16 确切版本（ERPNext `v16.64.2` / Frappe `v16.69.1`，
  用户 2026-12-31 定版改钉稳定版）。原定版（2026-12-30）为上游 `develop`
  （v17 开发版，分支 `panhub-dev`，起点 `7b099d9`），但官方原版 `frappe_docker`
  已复现 Desk 崩溃 `Unknown column 'not_a_desk_shell'`（官方代码与表结构对不齐，
  非二开问题），故基线改钉稳定版：二开分支 `panhub-16` 基于上游 version-16，
  `panhub-dev` 保留作 develop 存档、不再往里加功能。
- 定位：食品工厂仓储/生产现场业务系统，优先调用 ERPNext 原生能力
  （Item / Batch / Warehouse / Stock Entry / Purchase Receipt / Material Request 等），
  原生没有的（建托联动、抄码、标签三路打印、PDA 扫码流程）才在新模块里新写。
- 界面：全中文；联动分步——不能一股脑全部显示在前端，做完上一步跳到下一步才显示下一步，
  字段自动带入。

## 2. 模块划分（fork 内新模块）

在 `erpnext/modules.txt` 末尾新增一行 `Panhub Warehouse`（上游 version-16 全文已核实，
见 staging 内 `erpnext/modules.txt`，仅末尾加一行），模块包 `erpnext/panhub_warehouse/`：

| 子域 | 职责 | 第一期 |
|---|---|---|
| 收货建托 | 收货单确认后联动跳建托；托台账（托号/物料/批次/公斤/箱数/状态） | ✅ |
| 抄码 | 进口箱码 GS1 解析、SIF 抄码规则、扫第一箱推算整托 | ✅（解析+推算） |
| 标签 | 四档 40×30 / 60×40 / 100×60 / 100×130；蓝牙 / USB / 网口三路打印 | ✅（模板+USB/网口，蓝牙待真机） |
| 入库 | 建托后联动入库到仓位，写原生 Stock Entry / Batch | ✅ |
| 领料 FIFO | 强制先进先出扫码领料，非最早批次拦截并说明 | ✅ |
| PDA 扫码 | PDA 页面扫码收货/建托/领料/盘点入口 | ✅（收货/领料） |
| 生产/品控/报表 | 生产投料、品控检验、库存报表 | 后续期 |

单位体系：箱 / 袋 / 件 / 个 / 桶 / 托，库存以公斤记、物料开批次管理。

## 3. 前端 A 路线：frappe-ui island 渐进换、Desk 兜底

- Desk（Frappe 原生界面）始终可用作兜底：Workspace「磐枢仓储」+ Desk Page 入口都在 Desk 内。
- 新页面用 frappe-ui（Vue 3）以 island 形式逐页嵌入 Desk Page，
  源码在仓内 `islands/src/<页面>/`，经 Frappe 资产构建（`*.bundle.js`）挂载，
  不另起独立 SPA、不换掉 Desk 壳。
- island 只调后端 whitelist 接口（`frappe.call` / fetch `/api/method/...`），
  业务规则全部在后端，前端不做假数据：未实现功能明示「未实现（占位）」。
- 渐进顺序：先首页状态页 → 收货建托分步页 → 标签打印页 → FIFO 领料页 → PDA 页；
  每页上线前 Desk 原生路径保留可回退。

## 4. 第一期闭环范围与验收标准

闭环：**收货建托 → 标签 → 入库 → FIFO 领料**（同一托货走完全程）。

1. 收货建托：录/扫收货信息 → 单据确认 → 联动跳建托（字段自动带入，不重复录）→
   生成托号与托台账；进口货扫第一箱 GS1/SIF 抄码推算整托箱数/公斤，可人工修正。
2. 标签：按物料类型（成品/原料/辅料/内包材/外包材）联动出对应标签，
   四档尺寸可选；USB、网口打印出纸，蓝牙路径留接口待真机验证（未验明说未验）。
3. 入库：建托完成联动选仓位入库，原生库存（Batch/公斤）同步增账，托状态流转正确。
4. FIFO 领料：扫托领料时系统只放行最早批次；扫到非最早批次拦截并提示应领哪一托；
   领料后库存与托台账同步扣减。
5. 全程中文界面；分步联动（下一步未到不显示）；PDA 扫码可完成收货与领料两步。

验收方式：用户在自己机器上拉分支跑起来，亲眼走完一托货的四步并确认；
代码推送/测试全绿不等于验收。蓝牙出纸、PDA 真机广播等外部依赖单列未验项，不默认通过。

## 5. 与上游合并策略

- 二开分支 `panhub-16` 基于上游 version-16 稳定线确切版本；升级时 merge 上游
  version-16 新补丁版并跑 `bench migrate`，不 rebase 改写已推送历史。
  `panhub-dev`（develop 基线）保留存档，不再合并、不再加功能。
- 改动面最小化：新功能集中在 `erpnext/panhub_warehouse/` 与 `islands/`，
  对上游文件的改动只允许 `erpnext/modules.txt` 加一行这类必要接线；
  确需改上游逻辑时单独提交并在提交信息标注 `upstream-patch:`，便于合并时定位冲突。
- 不 vendoring 上游整仓副本、不引入许可证不兼容的第三方代码；
  新增第三方前端依赖（frappe-ui 等）走仓内 package.json 钉版。

## 6. GPL 口径

- ERPNext 与 Frappe Framework 均为 GPL-3.0。本 fork 内的二次开发代码随仓分发时
  按 GPL-3.0 口径处理：保留上游版权与许可证声明，修改过的文件注明修改，
  对外分发（含给客户部署的交付物）须提供对应源码。
- 品牌名「磐枢 PANHUB」为自有标识，不冒充 Frappe/ERPNext 官方产品；
  上游商标与 Logo 不用于自有品牌宣传。
- 若将来要闭源分发，须先取得上游商业授权或将自有代码与 GPL 代码的边界重新评估——
  本规划默认按 GPL-3.0 合规路线推进，不预设闭源。

## 7. 当前骨架（本 staging）

最小可跑骨架，只含接线与状态页，未实现功能全部明示占位、无假数据：

- `erpnext/modules.txt`：上游 version-16 全文 + 末尾 `Panhub Warehouse` 一行。
- `erpnext/panhub_warehouse/__init__.py`、`api.py`：whitelist 接口
  `erpnext.panhub_warehouse.api.ping` 返回模块/版本/功能占位状态。
- `erpnext/panhub_warehouse/workspace/panhub_warehouse/panhub_warehouse.json`：
  Desk Workspace「磐枢仓储」，shortcut 指向首页面。
- `erpnext/panhub_warehouse/page/panhub_home/`：Desk Page 定义 + 挂载 island 的 JS。
- `islands/src/panhub_home/`：frappe-ui island 首页（Vue 组件调 ping 显示真实状态）。
- `erpnext/public/js/panhub_home.bundle.js`：Frappe 资产构建入口（把 island 打进 Desk）。

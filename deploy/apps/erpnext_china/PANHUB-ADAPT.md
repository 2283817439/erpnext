# erpnext_china — PANHUB vendor 与适配说明（现行基线 v16 稳定版）

> 2026-12-31 基线改钉稳定版（ERPNext v16.64.2 / Frappe v16.69.1，分支 panhub-16）：
> 本 app 原本就是 v16 向，`pyproject.toml` 版本声明已恢复上游 `<17.0.0`；
> 4 个 override 方法签名已逐字核对上游 version-16 原文，全部成立
> （get_charts_for_country / get_chart / get_coa / get_all_nodes）。
> 下文 v17 适配记录保留作历史，desktop_icons 的字段守卫兼容 v15-v17，不回退。


> 本目录是第三方 app 的 vendor 副本 + 本地适配，不是 PANHUB 自研代码。
> 上游更新时以本文件登记的改动清单为准重新核对，不要直接覆盖。

## 来源

| 项 | 值 |
|---|---|
| 上游仓库 | https://gitee.com/yuzelin/erpnext_china.git（README 安装命令所示） |
| 作者 / 发布者 | yuxinyong（pyproject / hooks.py `app_publisher`） |
| 版本 | v1.0.39（`erpnext_china/__init__.py` 的 `__version__`，未改） |
| 许可证 | MIT（`license.txt` 原样保留；注意上游 license.txt 中 `[year] [fullname]` 占位符未填，属上游原文，未擅自补写） |
| vendor 来源快照 | `~/workspace/projects/erpnext-china-audit/extracted/erpnext_china-master/`（2026-12-30 审计解包） |
| vendor 位置 | `deploy/apps/erpnext_china/`，共 113 个文件（约 4.0 MB），含 README、docs/、license.txt 及上游自带的 .editorconfig / .eslintrc / .pre-commit-config.yaml / .gitignore；无 .git |
| 功能面（上游） | 简体汉化（`translations/zh.csv` 25667 行 + `locale/zh.po`）、中国科目表 4 套（一般企业会计准则(2024) / 小企业会计准则(2024) / 小企业会计准则 / 民间非营利组织会计制度(2025)）、中国三大报表（资产负债表 / 利润表 / 现金流量表）及报表设置 DocType、公司创建默认税种税率与默认科目、中文金额大写、安装后改系统设置 |

## 目标基线

- frappe / erpnext 上游 `develop`，核查时两边 `__version__` 均为 `17.0.0-dev`。
- 核查方式：2026-12-30 经 GitHub 读上游 develop 对应文件原文比对签名与语义：
  - `frappe/erpnext`：`erpnext/accounts/doctype/account/chart_of_accounts/chart_of_accounts.py`、`erpnext/accounts/utils.py`、`erpnext/setup/doctype/company/company.py`、`erpnext/__init__.py`
  - `frappe/frappe`：`frappe/desk/treeview.py`、`frappe/model/document.py`、`frappe/__init__.py`

## 逐项适配改动（与源快照 diff 只有 2 个文件 + 本文件）

### 1. `pyproject.toml` — 版本声明放行 v17

- `[tool.bench.frappe-dependencies]`：`frappe`、`erpnext` 由 `>=15.0.0,<17.0.0` 改为 `>=15.0.0,<18.0.0`，并加注释标明本地适配。
- `[project] dependencies` 中两行注释掉的声明同步改到 `<18.0.0` 并注明。
- 其余（flit 构建、ruff 配置、`requires-python >=3.10`）未动。

### 2. `erpnext_china/chart_of_accounts/custom_accounts/custom_account.py` — override 适配

改动点均在代码内以 `PANHUB adapt (v17)` 注释标明：

1. **4 个 override 方法补类型标注**，与上游 develop 签名逐字对齐（见下表），使 Frappe whitelist 的类型强转生效（尤其 `is_root` 不再把字符串 `"false"` 当真值）。
2. **`get_all_nodes` 装饰器**：`@frappe.whitelist()` → `@frappe.whitelist(methods=["GET", "POST"])`，与上游 `frappe.desk.treeview.get_all_nodes` 一致；原写法只有 POST，GET 树请求会被拒。
3. **`get_coa` 根节点判定**：原代码只认 `parent == _("All Accounts")`；上游现行语义是 `parent = None if is_root else parent`。改为两者并存：`is_root`（bool 或 HTTP 字符串，经 `frappe.sbool` 归一）优先，`"All Accounts"` / 其译文作兜底。
4. **`get_chart` 补权限检查**：`existing_company` 分支加 `frappe.has_permission("Company", doc=existing_company, throw=True)`，与上游现行实现一致，不让 override 绕过上游新增的权限校验。
5. **路径解析改 `frappe.get_app_path(...)`**：`get_chart` / `get_charts_for_country` 原先硬编码 `<bench>/apps/erpnext/erpnext/...` 与 `<bench>/apps/erpnext_china/erpnext_china/...`；改为 `frappe.get_app_path("erpnext", ...)` / `frappe.get_app_path("erpnext_china", ...)`，与上游 `os.path.dirname(__file__)` 的思路一致，app 装在哪都能找到科目表 JSON。
6. **`get_charts_for_country` 防 `country_code=None`**：自定义科目表循环里 `fname1.startswith(country_code)` 在国家无 code 时会 `TypeError`；加 `country_code and` 守卫。
7. **科目元数据字段改用上游 `get_chart_metadata_fields()`**：上游 v17 的元数据字段表新增了 `account_category`；原代码硬编码字段表（两处）不含它，会把 `account_category` 误当科目节点。`erpnext_china_create_charts` 改用上游函数，并按上游现行 `create_charts` 写入 `account_category`（4 套中国科目表 JSON 目前未设置该字段，写入为 None，无行为变化）。
8. **删除本地重复定义的 `add_suffix_if_duplicate` / `identify_is_group`**：原文件 import 上游同名函数后又本地重定义覆盖之，本地版字段表缺 `account_category`（同上条）；删除后用上游实现（其余逻辑与本地版一致），随之移除不再需要的 `unidecode` import。
9. **建科目后重建树改按公司**：原代码全局 `rebuild_tree("Account")`（重排所有公司的 lft/rgt）；上游现行 `create_charts` 改用 `rebuild_company_accounts_tree(company)` 只重建新公司。改为优先用后者、ImportError 时回退全局重建（兼容旧版）；同时 `ignore_update_nsm` 旗标复位移入 `finally`。

未改的原有行为（登记备查，非 v17 不兼容）：

- `get_chart` 找不到模板时返回 `{}`（上游返回 None）；调用方均以真值判断，无影响。
- `get_charts_for_country` 把 `Standard` / `Standard with Numbers` 插在中国科目表之前（下拉顺序怪癖），保持原样未动。
- `get_coa` 显式把 `chart_data=get_chart(chart)` 传给上游 `build_tree_from_json(chart, chart_data)`：**这是必需的**——上游 `build_tree_from_json` 内部直调模块内 `get_chart`、不走 override，不传数据中国科目表预览会查不到。已核上游签名 `build_tree_from_json(chart_template, chart_data=None, from_coa_importer=False)`，双参调用仍合法。
- `erpnext_china_create_charts` 的 `account_currency` 取子节点值优先（上游仅 `custom_chart` 时才取），保持原样。
- `erpnext_china/__init__.py` 顶层 `import frappe`（os/importlib 未用）保持原样；bench 环境内无碍，flit 读动态版本走 AST 不执行模块。

## override 签名核查结果（上游 develop vs 本 app）

| override 目标 | 上游现行签名 | 本 app（适配后） | 结论 |
|---|---|---|---|
| `erpnext...chart_of_accounts.get_charts_for_country` | `(country: str, with_standard: bool = False)` | 同 | 参数一致；补标注 + 路径/守卫修复（改动 1/5/6） |
| `erpnext...chart_of_accounts.get_chart` | `(chart_template: str \| None, existing_company: str \| None = None)` | 同 | 参数一致；补标注 + 权限检查 + 路径（改动 1/4/5）。Standard 两种模板仍委托上游原函数 |
| `erpnext.accounts.utils.get_coa` | `(doctype: str, parent: str, is_root: bool \| None = None, chart: str \| None = None)` | 同 | 参数一致；内部根节点语义与上游分叉，已对齐（改动 3） |
| `frappe.desk.treeview.get_all_nodes` | `(doctype: str, label: str, parent: str, tree_method: str \| None, **filters)`，`whitelist(methods=["GET","POST"])` | 同 | 参数一致；装饰器方法集原不符，已改（改动 2）。上游现行实现内部已做 override 解析 + `is_whitelisted` + HTTP 方法校验，本 app 的预解析与之幂等（已解析的方法名不是 override 键，再解析不变），且直调原函数不递归 |

辅助 API 在 develop 仍存在（已核）：`frappe.as_unicode`、`frappe.sbool`、`frappe.get_app_path`、`frappe.override_whitelisted_method`、`frappe.utils.nestedset.rebuild_tree`、`get_account_tree_from_existing_company`、`build_tree_from_json`、`get_chart_metadata_fields`、`rebuild_company_accounts_tree`。

## doc_events 钩子兼容核查

`hooks.py` 的 `doc_events` 未改，逐项核对 develop：

- `"*"` 通配仍支持：`frappe/model/document.py` 的 `run_method` 合成器合并 `doc_events[doctype]` 与 `doc_events["*"]` 两个来源。
- 事件名 `validate` / `before_save` / `before_submit` / `before_insert` / `after_insert` / `on_update` 在 develop 的 document.py 中均有对应 `run_method(...)` 触发点。
- 处理函数签名 `(doc, method)` 与现行调用约定一致（`print_utils.set_chinese_in_words(doc, method=None)`、`doc_events.company_*(doc, method)`）。
- Company 流程旗标在 develop 仍被上游消费：`ignore_chart_of_accounts`（company.py on_update 两处判断）、`frappe.flags.country_change`、`ignore_root_company_validation`、`create_default_warehouses()` 方法均存在；`validate_coa_input` 不校验科目表模板名是否在上游列表内，中国科目表名可正常落库。
- 注意（行为登记，未改代码）：上游 v17 Company.on_update 新增 `sync_financial_report_templates(chart_of_accounts, existing_company)`，位于 `ignore_chart_of_accounts` 判断之内——选中国科目表时该同步被跳过，中国科目表对应的财务报表模板不会自动同步，须实测确认影响（本 app 自有三大报表走自有设置 DocType，不依赖该模板的可能性较大，但未验）。
- 同理 `install_country_fixtures` / `setup_taxes_and_charges` 依赖 `country_change` 旗标时机；本 app 在 `company_on_update` 里建科目/仓库并由 `set_company_default` 设置默认科目与税种模板（`chart_of_accounts/company_default/utils.py`），与上游默认流程的先后关系须装机实测。
- `"*"` 的 validate/before_save/before_submit 每次保存都跑中文大写重写：只对带 `in_words`/`base_in_words` 字段的 DocType 生效（先查 `doc.meta.get_field`），无字段直接返回；性能与副作用未实测。
- `after_install`（`setup/install.py` + `desktop_icons.ensure_desktop_icons`）与 `after_migrate` 钩子名现行有效；install 内对 `Desktop Icon` / `Workspace Sidebar` 做了 `table_exists` 守卫。`setup_wizard_requires`、`app_include_icons`、`override_whitelisted_methods` 钩子名在 develop 仍被引用（frappe/boot.py、frappe/www/desk.py、frappe/__init__.py）。
- `hooks.py` 图标路径已自带 v16+ 判断（`_frappe_major >= 16` 加 `/assets/` 前缀），v17 走新路径，无需改。

## 本地验证（2026-12-30，未装机）

- Python 编译：全 app 54 个 `.py` 文件 `py_compile` 全部通过。
- JSON 解析：全 app 26 个 `.json` 文件（科目表 4 套、fixtures、DocType/Report/Workspace 定义等）全部可解析。
- `pyproject.toml` 可被 tomllib 解析，frappe-dependencies 为 `>=15.0.0,<18.0.0`。
- 4 套中国科目表文件名均以 `cn` 开头、JSON 内 `country_code="cn"`、`name` 与 `doc_events.china_coa` 列表一致，`get_charts_for_country("China")` 的文件名前缀匹配逻辑成立（静态核对）。
- 与源快照 `diff -rq`：仅 `pyproject.toml`、`custom_account.py` 两文件不同，另新增本文件。

## 未验项（须装机实测，不要默认通过）

1. 未在 bench/docker 里真正 `bench get-app` / `install-app erpnext_china`：flit 构建、fixtures 导入（custom_field / property_setter / cash_flow_code）、DocType 同步、翻译加载均未验。
2. `deploy/apps.json` 目前只有 erpnext（panhub-dev 分支）；本 vendor 目录如何进镜像（apps.json 加条目 / 构建上下文拷贝 / volume 挂载）不在本任务范围内，未接线，`create-site` 也未加 `--install-app erpnext_china`。
3. 首次初始化向导选中国科目表建公司的全流程（setup_wizard.js、科目树预览 get_coa/get_all_nodes、建科目、默认科目/税种/仓库）未实测；`sync_financial_report_templates` 被跳过的影响未确认（见上）。
4. 三大报表（fin_balance_sheet / fin_profit_and_loss_statement / cash_flow）与报表设置 DocType 在 v17 的查询/权限/打印未实测；其内部 whitelist 方法未逐个核签名（非 override，风险较低）。
5. 汉化覆盖率与 v17 新增字符串的未译情况未统计；`zh.po` 与 `zh.csv` 双轨以哪份为准未核（Frappe 现行以 translations/*.csv 为主）。
6. `after_install` 改系统设置（语言 zh、国家 China、币种 CNY、时区 Asia/Chongqing、禁用四舍五入与英文大写、停用非中文 UOM 等）只在未完成初始化时执行；已初始化站点后装本 app 的行为（仅图标）未实测。系统设置字段名在 v17 是否仍存在未逐个核。
7. doctype_js 三个脚本（采购订单/销售订单/销售发票）与 v17 Desk 前端 API 的兼容未验。
8. 上游 develop 仍在变（17.0.0-dev）：override 目标函数若再改签名/语义，本适配需复核；建议每次 merge 上游 develop 后重跑本文件核查表。

## 2026-12-31 实测修复：after_install 找不到「中国财务报表」

- 现象：用户站点续装时 erpnext 已装，erpnext_china 在 `after_install -> desktop_icons.ensure_desktop_icons` 插入 Desktop Icon 时报 `LinkValidationError: 找不到链接至: 中国财务报表`。
- 根因：包内 Workspace 定义在 `erpnext_china/erpnext_china/workspace/中国财务报表/中国财务报表.json`，但 v17 develop 安装钩子执行时标准 Workspace / Workspace Sidebar 记录可能尚未同步；Desktop Icon 的 `link_type="Workspace Sidebar"`、`link_to="中国财务报表"` 是动态链接，插入即校验同名 Workspace Sidebar 存在，原代码只在 Workspace 已存在时更新图标、没有先补齐链接落点，半装站点每次续装都会卡在同一处。
- 修复：`desktop_icons.ensure_desktop_icons` 先按包内 JSON 幂等补齐 Workspace（完整定义失败时退最小定义，后续 migrate 同步完整定义），再按当前表字段幂等补齐同名 Workspace Sidebar，最后才创建/更新 Desktop Icon；字段均按 `get_table_columns` 过滤，兼容字段增减。镜像标签 bump 至 `panhub-dev-china4` 防旧镜像复用。
- 本地验证：stub frappe 模拟半装站点（Workspace/Sidebar/Icon 均缺失且 Desktop Icon 做动态链接校验），连续执行两次均成功且只生成一条中国财务报表 Workspace、Workspace Sidebar、Desktop Icon；Python 编译通过。未真 bench 装机，等用户不清卷重跑 create-site 实测。

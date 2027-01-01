# 磐枢 ERPNext 稳定版 v16 部署（端口 8105）

从头写的新部署，旧 PANHUB/cork/Odoo/Yudao/Sork 部署文件一律不复用。

## 组成

| 项 | 值 |
|---|---|
| frappe 框架 | `frappe/frappe` 标签 `v16.69.1`（version-16 稳定线确切版本，Python 3.14 / Node 24） |
| erpnext 应用 | `2283817439/erpnext` 分支 `panhub-16`（见 `apps.json`，起点为上游 `frappe/erpnext` `v16.64.2`） |
| erpnext_china 应用 | 汉化 / 中国财务独立 app，源码 vendor 在本目录 `apps/erpnext_china/`（**不在** `apps.json` 里，不从 git 拉） |
| 镜像 | 自建：本目录本地 `Containerfile`（基于上游 `frappe_docker` custom Containerfile 钉提交 `b67b770dd90dc6062bc6c1c02f1974f2151f9188`，见其文件头说明） |
| 数据库 / 缓存 | MariaDB 11.8 / Redis 7（cache、queue 各一） |
| 访问 | `http://localhost:8105`（frontend nginx 8080 映射） |
| 站点名 | `frontend`（靠 `FRAPPE_SITE_NAME_HEADER`，不用改 Windows hosts） |

## 基线说明

用户 2026-12-31 定版改钉稳定版：基线为上游 version-16 确切版本
（ERPNext `v16.64.2` / Frappe `v16.69.1`），二开分支 `panhub-16`。
原 develop（v17 开发版）基线分支 `panhub-dev` 保留存档：官方原版
`frappe_docker` 已复现 Desk 崩溃 `Unknown column 'not_a_desk_shell'`
（官方代码与表结构对不齐，非二开问题），故避开开发版。
注意：develop 建的站点数据库不能降级到 v16，切换必须清卷重建
（见「清卷重建」，旧站数据会被删掉，8105 无正式数据时才做）。

## erpnext_china 接入方式

上游 `frappe_docker` custom Containerfile 只装 `apps.json` 里列的 git
仓库（`bench init --apps_path`），且原来构建 context 是远程
`frappe_docker` 仓，本地目录进不去。所以改为本地构建：

- `compose.yaml` 的 build context 改为本目录 `.`，dockerfile 为本地
  `Containerfile`；`FRAPPE_BRANCH=v16.69.1` 与 `apps_json` secret
  （拉 erpnext `panhub-16`）保持不变。
- 本地 `Containerfile` 基于上游钉版形态（`resources/core/*` 为上游
  原样副本，MIT 许可证见 `resources/frappe_docker-LICENSE.txt`），
  只在 builder 阶段多一步：把 `apps/erpnext_china/` COPY 进 bench 的
  `apps/`，`pip install -e` 装入并 `bench build` 其前端资产与翻译。
  这一步在 `bench init` 之后，改 erpnext_china 源码重建时
  frappe/erpnext 层走缓存、不用重新下载。
- `configurator` 用 `ls -1 apps > sites/apps.txt` 生成应用清单，
  bench 里有 erpnext_china 目录，清单自然包含它；compose 里另加了
  两行 grep 硬校验，镜像里没有 erpnext_china（比如用了旧镜像）时
  configurator 直接失败报错，先 `docker compose build` 重建镜像。
- 建站顺序固定 erpnext → erpnext_china：新站
  `bench new-site --install-app erpnext --install-app erpnext_china`。
- 存量站不用清卷也能补装：再跑一次 `create-site`，它对已存在的站
  只执行 `install-app erpnext_china`；已装过则打印 already installed
  直接跳过（幂等，可重复执行）。但注意：旧站若已走完初始化向导、
  公司与科目表已生成，补装 app 不会重建已有公司的科目——要按中国
  财务从零验收（向导选中文/中国、科目表按中国准则生成），见下面
  「清卷重建」。

### 清卷重建（删站点和数据库，确认没要留的数据再做）

```bat
cd /d D:\erpnext-panhub\deploy
docker compose down -v
docker compose build
docker compose up -d db redis-cache redis-queue configurator
docker compose --profile init run --rm create-site
docker compose up -d
powershell -ExecutionPolicy Bypass -File check.ps1
```

`down -v` 会删掉站点卷和数据库卷，里面的公司、单据全没了，不可恢复。
只是更新代码/镜像、或给存量站补装 erpnext_china 时**不要**清卷，
按上面存量站办法重跑 `create-site` 即可。

## Windows CMD 验收命令（全文，目录写死 D:\erpnext-panhub）

前提：Docker Desktop 已启动。以下在 CMD 里逐行执行，不要用 PowerShell 敲
（自检那行是 CMD 里调 PowerShell 脚本，照抄即可）。

```bat
cd /d D:\
git clone -b panhub-16 https://github.com/2283817439/erpnext.git erpnext-panhub
cd /d D:\erpnext-panhub\deploy
copy .env.example .env
notepad .env
```

在记事本里把 `.env` 两个 `CHANGE_ME_...` 改成自己定的密码，保存关闭。
`DB_ROOT_PASSWORD` 是数据库 root 密码，`ADMIN_PASSWORD` 是登录密码。

```bat
cd /d D:\erpnext-panhub
for /f %i in ('git rev-parse --short HEAD') do set APP_COMMIT=%i
cd /d D:\erpnext-panhub\deploy
docker compose build
docker compose up -d db redis-cache redis-queue configurator
docker compose --profile init run --rm create-site
docker compose up -d
docker compose ps
powershell -ExecutionPolicy Bypass -File check.ps1
start http://localhost:8105
```

说明：

- 构建前必须先设 `APP_COMMIT`（上面那行 `for /f ...`）：代码是按
  分支名拉的，不带提交号 Docker 会吃缓存、装的还是旧代码；带上后
  只重跑拉代码那层，系统层继续用缓存。`check.ps1` 会报出镜像里的提交号供核对。更新代码时同样：
  `git pull` 后重设 `APP_COMMIT` 再 build，不要清卷。
- 第一次 `docker compose build` 要下载 frappe v16.69.1 与 erpnext
  panhub-16 并构建前端资源（本地 `apps/erpnext_china` 一并装入镜像），
  耗时较长（视网速十几分钟到更久），中途不要关窗口。
- `create-site` 第一次建站按 erpnext → erpnext_china 顺序装两个 app；
  站点已存在时只补装 erpnext_china（已装则跳过），可重复执行。
  看到 `CREATE_SITE_DONE frontend` 且其上方 `list-apps` 输出含
  `erpnext_china` 即完成。
- `docker compose ps` 应看到 db、redis-cache、redis-queue、backend、
  frontend、websocket、queue-short、queue-long、scheduler 均为 running，
  configurator 为 exited (0)。
- 自检 `check.ps1` 五项硬校验全 `[PASS]` 且最后一行
  `SELF-CHECK: ALL PASS` 才算装好。它验状态码、Content-Type 和正文
  标记，抽查登录页引用的 CSS/JS 资源不是 HTML——防"资源 404 却回
  HTML 200"的裸页面假绿；并进 backend 容器用
  `bench --site frontend list-apps --format json` 与 `sites/apps.txt`
  核 erpnext_china 已装到站点（未登录 HTTP 没有可靠标记可判这件事，
  登录页语言取决于站点语言设置）。另有一项登录页中文软提示：
  `[WARN]` 只说明向导还没把站点语言设成中文，不算安装失败。

## 预期画面

1. 浏览器打开 `http://localhost:8105`：有样式的登录页（不是裸页面），
   用户名 `Administrator`，密码填 `.env` 里的 `ADMIN_PASSWORD`。
2. 首次登录：先走 ERPNext 初始化向导，语言选中文、国家选中国，
   再填公司名等，走完进 Desk。汉化与中国财务（科目表等）由
   erpnext_china 提供，具体内容以该 app 实际交付为准。
3. Desk 是 ERPNext 原生工作区（会计、库存等，中文界面），
   **还没有**磐枢仓储——这是对的，说明底座干净。
4. 第一期业务代码已在 `panhub-16`：登录 → Desk → 左侧出现「磐枢仓储」
   工作区 → 点开是建托/标签/FIFO 等入口首页。那时再按这一条验收。

## 常用命令（都在 D:\erpnext-panhub\deploy 里跑）

```bat
cd /d D:\erpnext-panhub\deploy
docker compose ps
docker compose logs --tail=100 backend frontend
docker compose down
docker compose up -d
```

`docker compose down` 不删数据（数据在 Docker 卷里）。不要随手加
`-v`，加了会删站点和数据库；确要从零重来时按上面「清卷重建」做。

> 构建默认不装 Chromium（`INSTALL_CHROMIUM=false`，PDF 走 wkhtmltopdf）；
> 需要无头 Chromium 时改 compose.yaml 里该 arg 为 `"true"` 再 build。

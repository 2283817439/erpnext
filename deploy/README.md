# 磐枢 ERPNext 最新版（develop）全新部署（端口 8105）

从头写的新部署，旧 PANHUB/cork/Odoo/Yudao/Sork 部署文件一律不复用。

## 组成

| 项 | 值 |
|---|---|
| frappe 框架 | `frappe/frappe` 分支 `develop`（最新版，Python 3.14 / Node 24） |
| erpnext 应用 | `2283817439/erpnext` 分支 `panhub-dev`（见 `apps.json`，起点为上游 `frappe/erpnext` `develop` 最新） |
| 镜像 | 自建：上游 `frappe_docker` custom Containerfile，钉提交 `b67b770dd90dc6062bc6c1c02f1974f2151f9188` |
| 数据库 / 缓存 | MariaDB 11.8 / Redis 7（cache、queue 各一） |
| 访问 | `http://localhost:8105`（frontend nginx 8080 映射） |
| 站点名 | `frontend`（靠 `FRAPPE_SITE_NAME_HEADER`，不用改 Windows hosts） |

## 基线说明

用户 2026-12-30 定版以最新版二次开发：基线为上游 `develop`（v17 开发版），
二开分支 `panhub-dev` 已建。本目录 `deploy/` 随第一期代码进 `panhub-dev`
分支根目录。开发版风险：上游接口会变、无稳定镜像，靠改动面最小化控制。

## Windows CMD 验收命令（全文，目录写死 D:\erpnext-panhub）

前提：Docker Desktop 已启动。以下在 CMD 里逐行执行，不要用 PowerShell 敲
（自检那行是 CMD 里调 PowerShell 脚本，照抄即可）。

```bat
cd /d D:\
git clone -b panhub-dev https://github.com/2283817439/erpnext.git erpnext-panhub
cd /d D:\erpnext-panhub\deploy
copy .env.example .env
notepad .env
```

在记事本里把 `.env` 两个 `CHANGE_ME_...` 改成自己定的密码，保存关闭。
`DB_ROOT_PASSWORD` 是数据库 root 密码，`ADMIN_PASSWORD` 是登录密码。

```bat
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

- 第一次 `docker compose build` 要下载 frappe develop 与 erpnext
  panhub-dev 并构建前端资源，耗时较长（视网速十几分钟到更久），中途不要关窗口。
- `create-site` 只在第一次建站时跑；站点已存在会自动跳过，可重复执行。
  看到 `CREATE_SITE_DONE frontend` 即建站完成。
- `docker compose ps` 应看到 db、redis-cache、redis-queue、backend、
  frontend、websocket、queue-short、queue-long、scheduler 均为 running，
  configurator 为 exited (0)。
- 自检 `check.ps1` 三项全 `[PASS]` 且最后一行 `SELF-CHECK: ALL PASS`
  才算装好。它验状态码、Content-Type 和正文标记，并抽查登录页引用的
  CSS/JS 资源不是 HTML——防"资源 404 却回 HTML 200"的裸页面假绿。

## 预期画面

1. 浏览器打开 `http://localhost:8105`：有样式的登录页（不是裸页面），
   用户名 `Administrator`，密码填 `.env` 里的 `ADMIN_PASSWORD`。
2. 首次登录：先走 ERPNext 初始化向导（语言、国家、公司名等），走完进 Desk。
3. 当前纯上游阶段：Desk 是上游 ERPNext 原生工作区（Accounting、Stock 等），
   **还没有**磐枢仓储——这是对的，说明底座干净。
4. 第一期业务代码合入 `panhub-dev` 后：登录 → Desk → 左侧出现「磐枢仓储」
   工作区 → 点开是建托/标签/FIFO 等入口首页。那时再按这一条验收。

## 常用命令（都在 D:\erpnext-panhub\deploy 里跑）

```bat
cd /d D:\erpnext-panhub\deploy
docker compose ps
docker compose logs --tail=100 backend frontend
docker compose down
docker compose up -d
```

`docker compose down` 不删数据（数据在 Docker 卷里）。不要加 `-v`，
加了会删站点和数据库。

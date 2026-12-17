# Ormosia 2.0

独立重构工程。包含若依管理后台与微服务基座、四个业务服务骨架、MySQL 初始结构和隔离验证工具。尚未实现 Flutter 客户端、IM 收发、钱包记账或真实支付。

- [开发约定与项目上下文](AGENTS.md)
- [开发方案和阶段验收](docs/development-plan.md)
- [数据库关系、业务约束与迁移](docs/database.md)
- [新业务库 DDL](sql/ormosia/) · [只读核对](sql/checks/reconcile.sql)
- [若依上游说明](README.ruoyi.md) · [后端许可](LICENSE) · [管理端许可](ruoyi-ui/LICENSE)

后端基于 [RuoYi-Cloud v3.6.9](https://github.com/yangzongzhuan/RuoYi-Cloud/tree/d01367ce058c61be017d746089547bd56b46e816)，上游远端名为 upstream。管理端来自 [RuoYi-Cloud-Vue3 的 TypeScript 分支](https://github.com/yangzongzhuan/RuoYi-Cloud-Vue3/tree/87d91d26fcc90e3ede17e9cb668fe1b6cf2e05ed)，代码随本项目维护。两端均保留原始许可。本地分支 codex/ormosia-v2，未关联业务远端。

## 1. 构建

验证环境为 Windows、JDK 17、Maven 3.9.11、Node 24、npm 11、Python 3 标准库、MySQL 8.3。使用项目根目录作为工作目录。若 Maven 未加入 PATH，可用 IDEA 的 Maven 工具窗口运行根工程 package，或使用本机脚本。

```powershell
cd D:\code\ormosia-v2
.\scripts\build.ps1
```

等效构建命令如下。首次需下载依赖。上游 pom 指向阿里云 Maven 公共仓库。npm 使用官方 registry，不修改用户级配置。

```powershell
mvn -B -ntp package
cd ruoyi-ui
npm.cmd ci --registry=https://registry.npmjs.org/
npm.cmd run build:prod
cd ..
```

## 2. 无需连接既有业务环境的验证

```powershell
# 顺序启动四个服务，在本机随机端口检查健康，随后关闭
python -B scripts/verify_services.py

# 在系统临时目录初始化新的 MySQL 实例、验证 SQL 与四个服务的数据库健康状态
python -B scripts/verify_mysql.py --bin "D:\mysql-8.3.0\bin" --services

# 可选，额外启动隔离 Redis 和管理端后端，验证网关验证码。路径按本机调整
python -B scripts/verify_mysql.py --bin "D:\mysql-8.3.0\bin" --services --redis-server "D:\redis\Redis-x64-5.0.14.1\redis-server.exe"
```

脚本只接受 MySQL 的安装 bin 路径，不接受现有数据库连接。它使用独立数据目录和本机临时端口，确认实例数据目录匹配后才导入 SQL。Windows 请用普通开发用户，日志在 target/smoke。脚本退出时停止自建进程、清除临时数据。验证不会向现有 Nacos 注册服务，不使用真实支付渠道。

### 临时预览管理后台

终端一在项目根目录运行以下命令，保持窗口开启。该模式仅供本机开发，使用上游样例数据。请勿开放到公网。

```powershell
python -B scripts/verify_mysql.py --bin "D:\mysql-8.3.0\bin" --redis-server "D:\redis\Redis-x64-5.0.14.1\redis-server.exe" --preview
```

终端二进入 ruoyi-ui，执行终端一输出的整行 PowerShell 命令，将本次随机网关地址传给 Vite。访问 Vite 打印的本地地址（默认 http://127.0.0.1:5173）。使用若依本地初始化的管理员和页面验证码。结束时先关闭 Vite，再到终端一按回车。所有临时数据随之丢弃。

预览只启动网关、认证和系统服务，通过本地服务列表解析实例，使用临时配置库的开发配置。文件、定时任务、代码生成与监控等扩展服务需要完整环境。管理端登录表单不再预填演示密码，首页仅显示当前权限及路由均可用的管理入口。

管理端「系统管理 → 参数设置」按键名搜索 `ormosia.cash.`，可改 USDT、银行卡、支付宝六项最低额。充值按实付币种，提现按含费红豆总额。默认 0 表示无额外门槛。已支持后台保存和订单快照约束，充提服务读参、报价、入账及行情抓取待实现。详见[配置口径](docs/database.md#充提最低额)。

## 3. 新服务启动方式

| 服务 | HTTP 端口 | 数据库 | 环境变量前缀 |
|---|---:|---|---|
| ormosia-social | 9410 | ormosia_social | ORMOSIA_SOCIAL |
| ormosia-im | 9411 | ormosia_im | ORMOSIA_IM |
| ormosia-wallet | 9412 | ormosia_wallet | ORMOSIA_WALLET |
| ormosia-payment | 9413 | ormosia_payment | ORMOSIA_PAYMENT |

```powershell
java -jar ormosia-services/ormosia-social/target/ormosia-social.jar
# 在另一个终端中
Invoke-RestMethod http://127.0.0.1:9410/actuator/health
```

默认只监听回环地址，不启用数据库和注册发现。状态 UP 仅表示 JVM 与 HTTP 层可用。连接数据库要启用 `--spring.profiles.active=db`，设置对应前缀的 `_USER`、`_PASSWORD`，可选 `_URL` 和 `_PORT`。默认 URL 指向本机 3306 对应库，应用不自动修改表结构。数据库账号应按服务最小授权，凭据通过本机安全配置注入。

新服务在需要注册时设 `ORMOSIA_DISCOVERY=true`、`ORMOSIA_NACOS`、`ORMOSIA_NAMESPACE` 和可达的 `ORMOSIA_BIND`，使用组 ORMOSIA_V2。若依原版应用仍使用各自 bootstrap.yml 和 Nacos 配置。未来接入网关时需明确组、命名空间、鉴权和路由。当前没有对外业务路由。

## 4. 持久环境初始化

**严禁在旧库执行上游初始化 SQL。** 上游 ry_config 脚本包含 DROP DATABASE，系统和 Quartz 脚本包含 DROP TABLE。默认推荐先运行上述临时验证。若需持久环境，请使用独立空 MySQL、Redis 与 Nacos 实例。

1. 在新的 MySQL 实例里创建 UTF-8 的 `ry-cloud`。使用同一个选中该库的客户端先后导入 sql/ry_20261117.sql、sql/quartz.sql、[充提参数](sql/ormosia_cash_config.sql)。最后一项使用支持 DELIMITER 的客户端，仅初始化一次。通过 sql/ry_config_20260918.sql 创建独立的 `ry-config` 配置库。当前不需要 Seata 示例库。
2. 在同一新实例使用支持 `DELIMITER` 的 MySQL 客户端，依次导入 [01 社交](sql/ormosia/01_social.sql)、[02 IM](sql/ormosia/02_im.sql)、[03 钱包](sql/ormosia/03_wallet.sql)、[04 支付](sql/ormosia/04_payment.sql)。脚本自行建库和选库，不含 DROP，不允许重复执行。启用严格 SQL 模式，遇到错误立即停止，禁止使用 --force。所有真实通道初始关闭。新结构共 58 张表，使用 `wallet_flow` 做账单和对账。`sql/baseline/20261217` 是初稿留档，不能作为初始化或迁移脚本执行。现有库切勿重跑建库脚本。
3. 为独立 Nacos 配置其数据库与鉴权，核对 DEFAULT_GROUP 下 application-dev.yml 和各服务 dev 配置。替换示例数据库、Redis、对象存储等地址和凭据。检查若依认证签名配置、默认管理员凭据、示例任务及管理端点暴露范围，禁止直接沿用默认配置对外部署。
4. 启动 Redis、Nacos，再启动 ruoyi-system、ruoyi-auth 和 ruoyi-gateway。默认端口依次为 9201、9200、8080。开发代理把 /dev-api 转到本机 8080，可用 ORMOSIA_GATEWAY 覆盖。生产管理端的 /prod-api 由反向代理转发。上游 docker 目录是若依示例，未包含新版四个服务，不是当前项目的一键部署入口。

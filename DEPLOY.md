**源头中转 [yeclaw.cc](https://yeclaw.cc)**

# 部署、接入与回退

适用环境为已经完成初始化的 Sub2API v0.2.30 标准模式主站。首次部署需要主站管理员安装扩展、配置网关和检查数据库。之后接入新域名只需在管理页操作。生产配置、数据库、证书、日志和用户上传文件应保存在构建目录之外。

## 1. 核对版本和备份

- 准备干净的官方源码，核对提交 `bbdd6de93857a7c3c1a678488f9a963ba4406896`、LF 换行和现有部署方式。已有其他定制时，在单独分支合并并重新验收。安装器会拒绝覆盖冲突文件。
- 保留原镜像、应用数据、网关配置、环境文件、会话签名与加密配置、数据库和证书。记录 Compose 项目名、网络名、卷名和镜像版本。先在隔离环境演练恢复。
- 安装器要求 Python 3.9+。在源码目录之外解压本功能包。核对 ZIP 的外部 SHA-256，再进入解压后的目录。以下命令在同一 Linux 终端执行。

```sh
set -eu
KIT="$PWD"
sha256sum -c SHA256SUMS
SOURCE="$(cd ../sub2api-v0.2.30 && pwd)"
test "$(git -C "$SOURCE" rev-parse HEAD)" = bbdd6de93857a7c3c1a678488f9a963ba4406896
python3 "$KIT/install.py" check --source "$SOURCE"
python3 "$KIT/install.py" apply --source "$SOURCE"
python3 "$KIT/install.py" verify --source "$SOURCE"
```

完整安装后可以重复执行 `apply`，不会重复写入。备份位于源码目录旁的隐藏目录，请与对应安装包一并保存。安装器只核对目标和关键基底文件，不能代替提交检查。

## 2. 预检数据库

先在已恢复的副本演练。用已配置好的 PostgreSQL 客户端确认当前连接和搜索路径，避免将口令写进命令或版本库。

```sh
psql -X -v ON_ERROR_STOP=1 -c 'SELECT current_database(), current_user, current_schema()'
psql -X -v ON_ERROR_STOP=1 -f "$KIT/preflight.sql"
```

预检在只读事务中检查上游结构、迁移号、对象名冲突以及已有迁移的摘要。首次启动新程序时，上游自动迁移器会运行 `254_partner_sites.sql`。它会增加会员的站点归属、站点与资金表、面值计算函数、索引等。**未启用副站也会执行迁移。** 用户表变更和支付订单索引构建可能等待数据库锁，先用数据副本评估窗口。迁移号冲突、摘要不匹配或部分对象已存在时，请停止并核对来源。不要独立执行迁移文件或改写已登记的摘要。

## 3. 构建一份主副站共用的应用

### 使用 Docker BuildKit

```sh
python3 "$KIT/install.py" verify --source "$SOURCE"
DOCKER_BUILDKIT=1 docker build --build-arg VERSION=0.2.30-yeclaw-portals.1 \
  --build-arg COMMIT=bbdd6de-portals.1 -t yeclaw-portals:0.2.30-r1 "$SOURCE"
docker image inspect --format '{{.Id}}' yeclaw-portals:0.2.30-r1
```

安装器核对官方 Dockerfile、忽略规则、入口脚本及安装状态。构建前请确认所有 SQL 迁移保留 LF 换行。以上命令生成本地镜像 `yeclaw-portals:0.2.30-r1`。它不推送镜像、不启动服务。已有同名镜像时先为旧版本保存独立标签。前端已嵌入主程序，无需静态目录挂载。

### 在 Linux 本机构建

也可使用上游对应的 Node.js 24、pnpm 9、Go 1.27.5 自行构建。先准备好锁定版本的依赖。

```sh
(
  cd "$SOURCE/frontend"
  pnpm install --frozen-lockfile
  pnpm run build
)
(
  cd "$SOURCE/backend"
  go mod download
  CGO_ENABLED=0 go build -trimpath -tags embed -o ../sub2api-portals ./cmd/server
)
```

保留原运行依赖、数据目录、环境设置和服务账号。二进制方式部署时，将 `PARTNER_SITES_CONFIG` 设置为服务账号可读的配置文件绝对路径。主站和副站的页面、静态资源、API 都应转给同一应用。

## 4. 配置域名与证书

将 [示例配置](partner-sites.example.json) 和 [Caddyfile](Caddyfile) 复制到构建树外。替换副本中的示例值。

| 配置 | 含义 |
| --- | --- |
| `origin` | 主站 HTTPS 来源，例如 `https://console.example.com`。使用小写域名，不带路径、端口或末尾斜线。与 `PRIMARY_DOMAIN` 一致。 |
| `ingress` | 客户需要解析到的公网 IP 列表。所有 A、AAAA 结果都必须在这里。示例地址不可用于真实解析。 |
| `reserved` | 不能绑定为副站的域名及其下级域。主站主机名自动保留。将其他管理域名一并保留。 |
| `tls_address` | 应用访问本地网关 HTTPS 的固定地址。Compose 示例为 `partner-gateway:443`，用副站域名进行证书校验。 |
| `ask_host` | Caddy 申请证书时访问应用的内部主机名，不带端口。Compose 示例为 `sub2api`。 |

主站使用独立域名匹配规则，网关清除来自客户端的 `X-Partner-Ingress`。副站由 HTTPS 通配入口设置该标记并保留真实 Host，所有请求都由应用再次校验。应用端口只能由可信入口访问。保留严格的 SNI 与 Host 一致性校验和流式响应转发。

证书签发策略路径 `/_partner-tls` 只供内部网关访问。外部请求直接返回 404。主站启用 Turnstile 时，允许副站通过主站 `/_partner-check/` 下的专用页面加载验证组件，保持该响应自己的嵌入策略。不要给所有响应统一追加禁止嵌入的响应头。未启用时无需配置该服务。

主站需已有可用的发信设置，副站注册要求邮箱验证。购买兑换码入口可选，填写公开、完整的 HTTPS 地址，避免写入登录信息或带私密参数的链接。系统不会代站长收款或自动向第三方商店发码。

## 5. 合并现有 Compose 项目

[覆盖配置](compose.portals.yaml) 按官方 `deploy/docker-compose.yml` 编写，要求 Compose 支持 `!reset`。如果已有网关占用 80 和 443，请合并域名规则，避免再启动一个占用相同端口的服务。保留原数据卷与证书卷。不要把空白示例配置套到现有数据库。

以下示例使用原有项目名及原环境文件。请先将 `EXISTING_PROJECT`、`EXISTING_ENV` 和 `PORTAL_SETTINGS_DIR` 设为自己的实际值。保留主站原有的其他 Compose 覆盖项，将本包覆盖文件放在最后。

```sh
: "${EXISTING_PROJECT:?set the existing Compose project name}"
: "${EXISTING_ENV:?set the absolute path to the existing env file}"
: "${PORTAL_SETTINGS_DIR:?set the absolute path to your private settings directory}"
export PRIMARY_DOMAIN=console.example.com
export PARTNER_CONFIG_FILE="$PORTAL_SETTINGS_DIR/partner-sites.json"
export PARTNER_CADDY_FILE="$PORTAL_SETTINGS_DIR/Caddyfile"
portals_compose() {
  docker compose -p "$EXISTING_PROJECT" --env-file "$EXISTING_ENV" \
    -f "$SOURCE/deploy/docker-compose.yml" -f "$KIT/compose.portals.yaml" "$@"
}
portals_compose config --quiet
portals_compose config --services
```

确认主站域名、卷和数据库连接均指向预期环境。先完成停写、备份和恢复演练，在计划窗口内切换。以下命令适用于现有 PostgreSQL、Redis 正常运行，使用包内 Caddy 且端口可用的场景。

```sh
portals_compose up -d --no-deps sub2api
portals_compose ps sub2api
```

等应用健康并复查迁移后，再启动对应网关。

```sh
psql -X -v ON_ERROR_STOP=1 -f "$KIT/preflight.sql"
portals_compose up -d --no-deps partner-gateway
portals_compose ps
```

若现有主站采用独立网关、外部数据库、不同网络或非标准端口，请把上面的服务名、内部地址和配置映射一并对齐。已有集群必须保证所有承接流量的应用实例都具备站点归属检查。

## 6. 接入与复验

1. 确认主站、管理页、原密钥、结算和发信都正常。新建一个测试普通账号作为站长。
2. 从主站「分组管理」授权普通余额分组。将测试域名解析到入口，从「副站管理」或「用户管理 → 更多 → 接入副站」接入，等到 DNS 与 HTTPS 都通过。如有异常，检查 A 和 AAAA 是否全部匹配、是否还开着代理、网关是否能访问内部应用。
3. 站长在「我的副站 → 系统设置」设置品牌、客服、充值及文档链接，再到「我的副站 → 分组管理」设置分组和别名。打开两个独立浏览器窗口交替访问不同域名，确认标题、图标、可用分组与账号互不混用。
4. 在隔离环境测试注册、重置密码、密钥管理、两种入账模式和历史费用。核对 [只读对账脚本](reconcile.sql)。确认暂停副站只影响目标域名。
5. 验收后再接入实际站点。普通副站的 HTML 和站点配置应保留 `private, no-store`，不要用只按路径区分的缓存。静态哈希资源可以缓存。

### 渠道状态和可用渠道

- 在主站启用渠道监控，选择 V2 被动聚合，启用 V2 配置并选中需要的分组、平台和模型。副站沿用上游的 PostgreSQL 聚合表和更新时间，无需另一套采集器，也不会主动调用模型。V1 的探测名称无法可靠绑定分组编号，因此不在副站开放。
- 每个副站只显示主站授权、站长启用且该会员可用的普通分组。状态数据还要匹配分组编号和平台。多站共用同一组时，状态反映共用渠道的服务质量，用户账单与资金仍按本站单独记录。副站不提供全站总览、排名、错误样本和吞吐量。
- 监控按原生设置每 60 或 300 秒刷新。服务重启后重新读取数据库，无需手工导入状态。若页面为空，请先检查开关、分组权限、V2 聚合任务和近期流量。数据更新时间或覆盖终点落后超过 15 分钟时隐藏矩阵。90 分钟视图也会过滤最近 15 分钟内没有新采样桶的分组。较长时间范围可查看有记录的历史区间。
- 「可用渠道」使用主站独立开关。请给有效渠道绑定分组，再检查本站授权与别名。改变任一开关后重新载入页面，确认入口和数据一致。
- 站长在主站改名或关闭某个分组后，已付费记录继续显示结算时的分组名和价格。主站重新授权时，站长需重新勾选该分组。

## 7. 暂停和回退

- **暂停一个站点**可在「副站管理」操作。恢复时重新验证域名。记录、设置和账号归属保留。
- **停用全部副站**时先停止对应入口的新请求并等待在途业务结算，再移除配置环境变量并重启具备站点隔离能力的版本，保留主站的身份隔离和数据库账本。未知域名不能转回主站。不要删除证书和数据卷。
- **仅恢复源码**可在原备份仍完整时执行下方命令。该命令不会切换镜像、撤销数据库迁移或冲销已发生交易。

```sh
python3 "$KIT/install.py" rollback --source "$SOURCE"
```

已有真实副站会员和交易后，不要把没有归属检查的老程序直接指向该库。应退回兼容账本的版本。需要灾难恢复时必须同时核对数据库、缓存、应用版本及备份后的新增交易，防止用户余额丢失或重复兑付。

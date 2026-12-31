**源头中转 [yeclaw.cc](https://www.yeclaw.cc/?aff=NQ7VQ4Q8)**

# Sub2API 一键副站系统验证记录

2026 年 12 月 31 日 · [Sub2API v0.2.34](https://github.com/Wei-Shaw/sub2api/tree/73c6954c498473e98a166d2143d5653dae8458d3) · `73c6954c498473e98a166d2143d5653dae8458d3`

使用全新官方源码、合成请求和一次性 PostgreSQL 17.12。通过 Git 匿名检出的 5,177 个文件与官方标签归档逐字节一致。逐版验证了从 v0.1.0、v0.2.0、v0.2.32、v0.2.33 升级的路径。详见[安装与升级](README.md)。

## 本次结果

| 部分 | 验证范围 |
| --- | --- |
| 源码 | 修改 84 个文件，新增 53 个文件，安装后 5,230 个源码文件。逐项比对上游本次涉及的 114 个路径 |
| 安装 | 64 项检查，覆盖预检、篡改识别、目标冲突、重复安装、中断恢复、回退、Git 正反应用以及跨版本升级。保持旧目录不变，新目录和首次安装逐文件一致 |
| 前端 | Node.js 24、pnpm 9 锁定安装、Vue 类型检查、412 个文件的 3,563 项 Vitest、Vite 生产构建和 189 个生成文件 |
| 后端 | Go 1.27.5。Linux amd64 嵌入式编译通过。文中功能专项的 11 个顶层用例连续三次通过。`unit,embed` 全包短测最终有 64 个包、14,969 个顶层测试通过，47 个测试事件标记为跳过，未执行完整外部集成套件 |
| PostgreSQL | 309 条官方迁移与 254 至 256 三条扩展迁移，共 312 条。四版历史库分别带 500 名会员及相关数据升级，再模拟一笔交接期写入 |
| HTTP | 主站和两个副站共完成 296 项检查，包括注册、身份、密钥、用量、兑换、公告、关站和域名释放 |
| 网关 | 本地 HTTPS、Caddy 和 PostgreSQL 联调，常规场景 290 项，公告及关站场景 291 项，其中有重复的基础检查 |
| 浏览器 | Chrome 184 次布局检查和 156 项交互断言，包含三种身份、17 列 CSV、公告、品牌及关站引导。另测关站清理存储及换人登录后迟到的资料请求 |
| 部署 | 37 项迁移预检，另有 28 项 SQL、模板、回退条件、Compose 及 Caddy 检查。四次进程重启场景验证持久化与状态更新 |

本轮还复核了模型不可用、WebSocket 调度与切换、Messages 错误转换、Responses 流式拒答、Gemini 图片去重和渠道探测。保留了官方依赖锁文件与迁移原文。通过本机 PostgreSQL 验证全局、平台、分组、地区四种告警静默范围，重复迁移后记录保留。未请求实际付费模型。

主站按前端域名白名单选择重置地址，副站使用已绑定的本站地址。验证旧站升级时，两份 254 迁移和两份 255 迁移按完整文件名各执行一次，重复运行时不会重新写入。

## 从解压包复测

先按 [部署指南](DEPLOY.md) 完成源码安装，保留 `KIT` 和 `SOURCE` 变量。首次安装依赖时需要访问自己的依赖镜像或使用已准备的缓存。首次安装前请确认 PostgreSQL 工具和 Go 版本符合要求。

```sh
set -eu
python3 "$KIT/install.py" verify --source "$SOURCE"
(
  cd "$SOURCE/frontend"
  pnpm install --frozen-lockfile
  pnpm exec vue-tsc --noEmit
  pnpm exec vitest run --maxWorkers=3 --minWorkers=1
  pnpm run build
)
(
  cd "$SOURCE/backend"
  go mod download
  CGO_ENABLED=0 go test -tags unit,embed -count=3 -run '^TestPartner' \
    ./internal/pkg/brandportal ./internal/service ./internal/repository \
    ./internal/server/... ./internal/handler ./internal/web ./cmd/server
  CGO_ENABLED=0 go build -trimpath -tags embed -o ../sub2api-portals ./cmd/server
)
python3 "$KIT/test_postgres.py" --source "$SOURCE"
```

数据库测试要求使用普通系统账号运行。需能在 `PATH` 找到 `initdb`、`pg_ctl` 与 `createdb`。也可用 `--pg-bin` 显式指定工具所在目录。如未安装 `createdb`，可使用 Python psycopg 3。脚本自行选择回环端口，建立两个一次性集群，各自运行迁移和测试，然后关闭清理。不会读取现有主站的数据库连接。测试时关闭 Go 依赖下载，请先准备好依赖。`partnerpg` 是测试标签，不要用于正式构建。

测试中的用户、域名和额度均为示例。客户浏览器测试连接真实的本地应用路由，站长和副站管理接口同样使用本地数据库。主站用户列表用合成行，提交接入和结果回查走实际本机接口。主站与本功能无关的部分请求使用模拟响应，客户端模型目录使用本地模拟模型。邮件由本机模拟收件箱接收，Redis 使用内存替身，DNS 为测试解析，Caddy 使用本地测试证书。验证码桥使用离线替身验证消息来源、回调、过期和六档显示宽度。

## 本版重点复测

- **独立公告**　在两个副站间切换。验证主站定向、未生效、已撤回和过期的公告不可选取，预览不发布。原文变化要重新预览。检查重复选取、编辑、独立已读、撤回、过期、账号切换和会话弹窗。模拟最后一步审计写入失败时，公告不落库。
- **升级与关站**　分别在 v0.1.0、v0.2.0、v0.2.32 和 v0.2.33 的数据库中写入 500 组会员、密钥和历史账务，再补齐该版本缺少的迁移。模拟旧版交接期又写入一组数据，关站时一并处理。核对关站事务故障回滚、12 个并发确认只有一次提交，原本金、冻结、欠款、状态与历史记录保留。
- **在途请求**　五轮并发关站覆盖注册、建密钥、定价、加款、核销和部分重叠的单笔与批量结算。检查迟到扣款归属不变且仅扣一次。
- **登录和重新接入**　核对旧会话、刷新令牌和密钥失效，原会员可在主站重新登录，原站长其他站点继续可用。原域名只显示品牌引导，登录目标不携带用户信息。单独确认后释放，再接入同名域名分配新站点编号。
- **回退保护**　有新公告或关站等新版数据时，[预检脚本](preflight.sql) 的严格模式会拒绝回到首版。详见 [回退条件](DEPLOY.md)。源码回退不会恢复数据库。

## 授权和状态刷新

- 测试覆盖主站授权、站长启用与会员个人可用范围的交集。个人限制收紧后，原密钥停用，分组、可用渠道与状态数据同步收窄。收回主站授权后再开放，不会自动恢复站长原先的勾选。历史已付费用量保留交易时的名称、售价和金额。
- V2 状态与可用渠道按开关分别控制。会员只访问按分组划分的矩阵。测试覆盖无数据、错误平台、未授权组、过期后恢复、个人倍率、浏览器重载和维护期间重新启动。
- 在同一个临时 PostgreSQL 实例上连续启动四个独立 Go 测试进程，依次验证初始化、重新读取持久数据、过期时隐藏记录和恢复后读取变化的错误率。重启测试覆盖应用进程和请求处理，不涉及容器运行时。

## 重点核账

- 同一余额码 24 路并发重试得到一笔入账。两副站争用一码以及主副站争用一码都只有一个成功核销。最后一条审计写入失败时，码状态、会员本金、站长余额和专属流水一并回滚。
- 20% 分成下测试了 125 面值兑换与 125 手工加款。前者返现 25，后者扣款 100。测试包括站长余额不足、0% 及 99.99% 分成、1 分面值、最小单位 0.00000001、部分还欠款、调价后重试和删除已用码后的历史记录。
- 在联调样例中，第一个副站验证了 0.00000001 的余额码，手工加款合计 200，站长划款 170，补差 12.50，主站消费 40 对应零售 50。第二个副站兑码合计 250，会员本金 200，站长返现 50，站长扣款 0。两站只读汇总的兑换、余额变动和补差差额均为零，异常行数为零。

## 验证边界

- 运行机没有 Docker 引擎。已用 Compose 2.40.3 校验配置，用 Caddy 2.11.9 在本机实际运行网关，未启动整套 Docker 容器。部署者还需验证实际镜像、端口、数据卷、DNS、公网证书、真实发信与外部验证服务。
- 未调用真实模型、扣取上游费用、连接实际商店或发放正式兑换码。上线前请用自己的测试站点核对完整请求、流式返回及账务。分组、密钥、用量统计和余额的本地验证不替代真实上游验收。
- 不同副站使用不同的 HTTPS 域名。按浏览器来源隔离登录数据，后端另行校验站点和会话归属。未验证同域名路径分站。

## 复测完整前端和后端短测

在已应用增量的源码根目录运行。请提前准备 Node.js 24、pnpm 9 和对应的 Go 依赖。先构建前端，让 `embed` 能读取生成的资源。

```sh
set -eu
(
  cd frontend
  pnpm install --frozen-lockfile
  pnpm exec vue-tsc --noEmit
  pnpm exec vitest run --maxWorkers=4 --minWorkers=1
  pnpm exec vite build
)
(
  cd backend
  CGO_ENABLED=0 go test -mod=readonly -buildvcs=false -short -timeout 12m -p 3 -tags unit,embed -count=1 ./...
)
```

## Go 测试的进程边界

用同一进程连续重复三遍时，以下三项在第一次通过，随后两次失败。官方 v0.2.34 原版和三个独立补丁的结果一致。统计处理器可能命中同进程缓存，后续轮次没有得到预期的仓库调用记录。未修改这些测试或管理端缓存实现。分别启动三次独立进程时，三项均通过。

- `TestAdminUsageStatsRequestTypePriority`
- `TestDashboardModelStatsRequestTypePriority`
- `TestDashboardTrendRequestTypePriority`

可在后端目录复核。第一条命令展示上述重复运行现象，第二段为独立进程回归。请分开执行。

```sh
go test -mod=readonly -tags unit -count=3 -run '^(TestAdminUsageStatsRequestTypePriority|TestDashboardModelStatsRequestTypePriority|TestDashboardTrendRequestTypePriority)$' ./internal/handler/admin
```

```sh
for n in 1 2 3; do
  go test -mod=readonly -tags unit -count=1 -run '^(TestAdminUsageStatsRequestTypePriority|TestDashboardModelStatsRequestTypePriority|TestDashboardTrendRequestTypePriority)$' ./internal/handler/admin || exit 1
done
```

旧版记录中的 `TestOllamaProbeCallback_StaleLongDoesNotOverrideNewShort` 和 `TestCommandCodeGatewayPassesThroughCatalogProtocols` 本次在官方原版及各独立补丁中分别重跑五次，均通过。

## WebSocket 空闲连接复测

扩展回归中，`TestOpenAIWSConnPool_IdleConnReleasesLastRequestContext` 偶尔未能在 5 秒内观察到请求上下文释放。官方原版同样出现过超时。该用例和 `openai_ws_client.go` 与官方一致。整组运行时，除该项外未见其他失败。每轮分别启动 Go 测试进程。

| 测试对象 | 每轮顶层用例 | 整组通过轮数 | 超时轮次 | 另一次分进程复测 |
| --- | ---: | ---: | --- | --- |
| 官方原版 | 1,486 | 1/2 | 2 | 1,486 项全部通过 |
| 本扩展 | 1,416 | 2/3 | 2 | 1,416 项全部通过 |
| 兑换码与缓存计费 | 1,575 | 2/3 | 1 | 1,575 项全部通过 |
| 兑换码与一键副站 | 1,507 | 3/3 | 无 | 1,507 项全部通过 |

分进程时单独运行空闲连接用例，再运行其余用例。合并后的包名和测试名清单与整组逐项一致。另将该项在官方原版、三个独立扩展和两种组合中各单测 10 次，合计 60 次通过。尚未确定整组运行偶发超时的根因。

```sh
cd backend
go test -mod=readonly -tags unit,embed -count=10 -run '^TestOpenAIWSConnPool_IdleConnReleasesLastRequestContext$' ./internal/service
```

## 与其他功能组合

在官方源码上用 Git 分别按两个方向应用同版补丁。兑换码加缓存计费生成 5,204 个相同文件，兑换码加一键副站生成 5,238 个相同文件。两套组合分别通过类型检查、3,497 和 3,567 项前端测试、生产构建、Linux amd64 编译、临时数据库测试。后端定向回归的整组与分进程结果见上文。组合安装需要用 Git 管理源码和回退。独立安装器按单一补丁验证完整文件。

**缓存计费与副站不能直接叠加。** 两个方向的 `git apply --check` 都在以下文件发生冲突。请使用独立安装方案，三包合并需要另行适配。

- `backend/internal/repository/usage_log_repo_dashboard.go`
- `backend/internal/repository/usage_log_repo_stats.go`
- `backend/internal/repository/usage_log_repo_trend.go`
- `backend/internal/service/api_key_auth_cache_impl.go`
- `frontend/src/views/admin/GroupsView.vue`

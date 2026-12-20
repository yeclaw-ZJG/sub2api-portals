**源头中转 [yeclaw.cc](https://yeclaw.cc)**

# 验收方法与已知边界

基底为官方 Sub2API v0.2.30，提交 `bbdd6de93857a7c3c1a678488f9a963ba4406896`。验证只使用合成账号、测试余额、本地数据库和回环网络。以下为 v0.1.0 功能包的独立验证结果。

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

## 已验证

| 范围 | 结果 |
| --- | --- |
| 源码与安装 | 官方源码 5,027 个文件，补丁更新 77 个、新增 39 个。全新目录共 5,066 个文件。28 项安装检查覆盖重复应用、冲突、备份异常、部分安装、写入中断、CRLF 恢复、Git 正反向校验和恢复后重装 |
| 前端 | Vue 类型检查、语言包校验、400 个文件内 3,449 项 Vitest 和生产构建通过。两份独立构建的 188 份前端资源逐一相同 |
| 后端 | 10 个副站专项测试各运行三次通过，含 6 个售价、8 个入账及 5 个调价算例。Linux amd64 嵌入式后端交叉编译通过 |
| PostgreSQL 17.12 | 306 条官方迁移再加本包迁移。连续运行迁移器、事务回滚、手工加款、调价、历史欠款及极小金额通过 |
| HTTP | 主站与两副站共 190 次检查，涵盖身份、验证码邮件、密码、密钥、用量、历史账单、兑码、渠道开关、个人权限、授权撤回、暂停及关闭后的归属隔离 |
| 网关及页面 | 回环 Caddy、内嵌 Vue、PostgreSQL 联调共 284 项检查。验证 308 跳转、Host 和证书、站点状态、静态入口一致、独立注入、HTML 不共享缓存、敏感路径隔离 |
| 浏览器 | Chrome 137 次布局检查、120 项断言，含两处开站入口、主站管理员、两名站长、两站客户、邮箱注册与重置、密钥增删改、客户端手动配置、17 列 CSV、渠道数据过期与恢复、品牌与图标、文档及购买入口、重复兑码和资金流水 |
| 部署材料 | 20 项迁移、占位模板、Compose 合并及 Caddy 检查，另校验文档中命令的 Shell 语法 |

测试中的用户、域名和额度均为示例。客户浏览器测试连接真实的本地应用路由，站长和副站管理接口同样使用本地数据库。主站用户列表用合成行，提交接入和结果回查走实际本机接口。主站与本功能无关的部分请求使用模拟响应，客户端模型目录使用本地模拟模型。邮件由本机模拟收件箱接收，Redis 使用内存替身，DNS 为测试解析，Caddy 使用本地测试证书。验证码桥使用离线替身验证消息来源、回调、过期和六档显示宽度。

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
- 扩大 Go 测试范围时出现两项非副站测试失败。在同一台 Windows 主机将两项测试各运行五次，原版及候选都能复现。`TestOllamaProbeCallback_StaleLongDoesNotOverrideNewShort` 两边分别失败 5 次和 5 次。`TestCommandCodeGatewayPassesThroughCatalogProtocols` 分别失败 5 次和 4 次。没有跳过或修改这些上游测试，后端全量通过尚未确认。
可在官方原版和已打补丁的源码目录分别执行下列命令复核两项失败。协议目录测试的复现次数存在波动。

```sh
(
  cd "$SOURCE/backend"
  CGO_ENABLED=0 go test -tags unit -short -count=5 \
    -run '^(TestCommandCodeGatewayPassesThroughCatalogProtocols|TestOllamaProbeCallback_StaleLongDoesNotOverrideNewShort)$' \
    ./internal/service
)
```

- 当前包针对指定上游提交。未验收其他扩展的叠加安装、更高版本、外部静态前端或多套独立数据库。迁移号、文件或账务入口有冲突时先做适配和重新验证。

# sing-box：macOS 本地按需代理

本机使用 Homebrew 管理 sing-box。HTTP 和 SOCKS5 共用 `127.0.0.1:19999`，不开系统代理，也不开 TUN。只有主动使用这个端口的应用才会进入分流规则。

## 安装与刷新节点

在 dotfiles 仓库根目录执行。以下命令使用 Apple Silicon Homebrew 的默认路径 `/opt/homebrew`，并需要 `python3`、`curl` 和已导出的 `SUB_URL`。订阅 URL 和生成的运行时配置都含凭据，不要提交或贴到日志里。

```bash
brew install sing-box
mkdir -p /opt/homebrew/var/log /opt/homebrew/var/lib/sing-box
./xdg_config/singbox/configgen && brew services restart sing-box
brew services info sing-box
```

安装和日常刷新都用不带参数的 `configgen`。它只生成配置，不会自行重启。需要 `subc`、`jq`、`python3`，以及支持 `tools fetch` 的 `sing-box`。`configgen` 通过 `subc` 读取订阅；找不到 `subc` 时会报错。

- 路由模板：[singbox.config.json](singbox.config.json)。调整规则后需重新生成配置。
- 输出位置：检测到 `/opt/homebrew/bin/sing-box` 时默认写入 `/opt/homebrew/etc/sing-box/config.json`，否则默认写入 `~/singbox.config.json`。可以用 `SINGBOX_CONFIG` 显式指定路径。
- 脚本从模板重建配置，不保留手工修改的路由。生成的文件权限为 `0600`；订阅读取、生成或校验失败时，不替换旧文件。

## 应用如何接入

Magpie 的 `agy-cli` provider 默认代理设为 `http://127.0.0.1:19999`。如果给某个账号单独配了代理，也要核对该账号实际用的是不是这个端口（是 **19999**，不是 1999）。独立运行 `agy` 时，可以只给这个进程指定代理：

```bash
HTTP_PROXY=http://127.0.0.1:19999 HTTPS_PROXY=http://127.0.0.1:19999 agy
```

普通客户端也可使用 `socks5h://127.0.0.1:19999`。例如：

```bash
curl --proxy socks5h://127.0.0.1:19999 -I https://www.google.com/
```

## 分流和美国节点

广告规则先拦截；命中 `geosite-google` 的连接走美国代理（包括已验证的 Gmail、YouTube 和 Antigravity API）。私网和国内流量直连，运行时配置的兜底也是 `direct`。例如，`run.app` 没有设置整域代理规则，不能假定 Antigravity 自更新端点也会走美国出口。

每次生成配置时，脚本从节点的旗帜或名称识别标称国家或地区，再通过该节点访问 Cloudflare Trace，用返回的 `loc` 校验出口。只把校验匹配的节点加入对应的 ISO 国家码组（例如 `US`、`JP`、`GB`）；不匹配和无法确认分别记录并跳过。如果没有通过校验的美国节点，生成失败，保留旧配置。

Google 规则只指向 `US`，其他地区组不会改变默认直连策略。`urltest` 使用 `https://www.gstatic.com/generate_204`，间隔 3 分钟、切换容差 50 ms。**Cloudflare 的国家码不等于 Google 的 API 地区判定**：如果 Cloudflare 认作 `US`、但 `agy` 返回 `Detected location: CN`，该节点仍会通过这里的通用校验。校验只在运行 `configgen` 时执行，不是定时任务。

可用 `SINGBOX_<国家码>_EXCLUDE` 手动排除该组的节点，例如 `SINGBOX_US_EXCLUDE`、`SINGBOX_JP_EXCLUDE` 或 `SINGBOX_GB_EXCLUDE`。值是逗号分隔的完整节点标签（订阅原名或生成后的标签，区分大小写，不支持通配符）。排除项不会探测，也不会写入生成配置；订阅里已不存在的标签没有影响。不设变量则不排除，后续刷新要继续排除时须再次传入或在本机导出。

```bash
SINGBOX_US_EXCLUDE=US-United-States-03,US-United-States-04 \
  ./xdg_config/singbox/configgen && brew services restart sing-box
```

## 验证与排障

```bash
brew services info sing-box
/opt/homebrew/bin/sing-box check -D /opt/homebrew/var/lib/sing-box \
  -c /opt/homebrew/etc/sing-box/config.json
tail -f /opt/homebrew/var/log/sing-box.log
```

- 在日志中找 `aicode.googleapis.com` 或 `daily-cloudcode-pa.googleapis.com`，同一连接 ID 的 `outbound/vless[US-…]` 表示走了美国节点；`outbound/direct[direct]` 表示直连。日志只能看到进入本地代理的连接，也不能判断模型请求是否成功。
- `agy` 若报 `User location is not supported for the API use`，先对照报错时间查出站节点。Google 的地区判定不一定与第三方 IP 地理查询一致；用 `agy` 的实际请求验证，不要只看测速结果。
- 日志级别为 `info`，会记录连接目标并持续增长；目前未配置轮转。

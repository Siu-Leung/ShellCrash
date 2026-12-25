# ShellCrash 零信任安全架构与全仓审计说明

本项目（`Siu-Leung/ShellCrash`）基于原作者 **Juewuy** 的开源 GPL-3.0 项目 ShellCrash 独立演进并完成全面安全重构。唯一代码主分支为 **`dev`**，二进制与静态资源分发分支为自主构建的 **`update`**。项目以**零信任、去外链、全自主可控、本地优先**为核心设计原则，确保安装、更新、订阅拉取转换、规则与面板资源、通知控制及二进制构建全部可控、可审计。

## 核心架构加固总览

| 类别 | 原有风险 / 行为 | 当前项目实现 |
|---|---|---|
| **订阅拉取与转换** | 在线转换把订阅 URL 发给第三方 `subconverter`（`sub.jwsc`/`v1.mk`），存在订阅泄露风险 | **内置零外泄本地拉取与转换引擎**（`scripts/libs/local_sub_convert.sh`）：仅直连原始订阅源下载到本地，纯 POSIX `sh`/`awk`/`base64` 处理 UTF-8 BOM 与流式 Base64 解码，识别明文 URI / Clash YAML / Sing-Box JSON，本地转义与正则过滤后套用本仓库规则模板生成纯本地 `type: file` / `type: local` 配置，定时更新与热更新均零外泄 |
| **纯净模式与公网防火墙** | `firewall_area=4`（纯净模式）下无防火墙拦截，但仍监听全网卡控制面板、DNS 与透明代理端口且无密码；公网拦截遗漏 DNS/Redir/Tproxy 端口 | 纯净模式下未显式开启 `public_support=ON` 时，Clash DNS / 控制面板及 Sing-Box 全部 4 个入站（`mixed-in`/`dns-in`/`redirect-in`/`tproxy-in`）默认仅绑定 `127.0.0.1`（`allow-lan: false`）；公网防火墙同步拦截代理、面板、DNS 与透明代理端口；`crash doctor` 纳入回环监听巡检 |
| **配置与命令注入防护** | `start.sh`/`task_cmd.sh` 存在通配符 `*) "$1"` 任意命令执行；`9_upgrade.sh`/`task_cmd.sh`/`override.sh` 存在间接变量 `eval` 与 `awk` 字段拼接注入；`set_config.sh` 缺引号转义与键名校验 | 移除全部通配符命令执行改为严格白名单；`get_version_var` 消除间接 `eval`；`set_config.sh` 新增 `quote_cfg_val`/`setconfig_quote`（POSIX 单引号转义 + 标识符校验 + 原子写入），覆盖全菜单与安装脚本；`awk` 统一改用 `-v`/`ENVIRON` 传参 |
| **TLS 证书校验（Fail-Closed）** | 默认 `skip_cert=ON`；多处脚本与 CI 硬编码 `-k` / `--no-check-certificate` 或使用 fail-open 判断 `!= OFF` | 全链路默认强制严格校验 TLS 证书（`skip_cert=OFF`，仅显式 `skip_cert=ON` 时跳过）；`install.sh`/`install_en.sh` 仅在显式设置 `SKIP_CERT=1` 时放行；PushPlus 与 DDNS 升级为 HTTPS；CI 流水线移除 `-k` |
| **自建 Telegram Bot 与推送** | 支持公共机器人中转；`bot_tg.sh` 缺 `TG_CHATID` 启动校验、未限 `limit=1` 且贪婪提取 `"id"` 可被正文伪造绕过；配置恢复未防 Tar-Slip；`tools/tg_bot.sh` 无 ChatID 校验 | 移除公共机器人中转与全部推广/引流链接，仅直连 `api.telegram.org/bot<自建TOKEN>`；强制数字型 `TG_CHATID`（含负数群组）与非空 `TG_TOKEN`；固定 `limit=1` 并严格提取消息头 `chat.id`；`_safe_tar_check` 拦截 `../`、绝对路径、符号链接、硬链接及设备节点 |
| **全链路自主供应链** | 依赖外部下载源、第三方规则集仓库、上游 Docker 镜像；新装空 `url_id` 时 `bin/*` 误拉 `@dev`；CI 过宽 `write-all` 权限与 `${file#bin/}` 缓存刷新失效 | 全仓统一指向 `Siu-Leung/ShellCrash`（脚本走 `dev`，内核/面板/GeoData/规则集走 `update`）；`web_get_bin.sh` 修复新装分支分流；全部 14 份规则模板与 6 个面板 URL 迁至本仓库 `@update`；Docker 改为本地自建 `shellcrash:local`；CI 全部收敛为最小权限并修复缓存刷新、版本更新与输入隔离 |
| **DNS / Sing-Box 与逻辑修复** | Sing-Box 私有 DoH 丢 path、`dns_protect=OFF` 未改 `dns.json` `final`、`source_ip`/`source_port` 字段不规范、密码含 `:` 被截断、`sb_inbounds.sh` 尾部多余逗号；`8_tools.sh` `stop_iptables` 误用 `iptables` 清理 IPv6；`fw_nftables.sh` `$$vm_ipv4` 笔误 | 逐项修复上述 JSON/YAML 语法与转义、IPv6 防火墙清理、`check_geo.sh` `find` 引号、`init.sh` shebang 锚定、`fw_filter.sh` `add_ip` 目标文件、`9_upgrade.sh` 退出码与正则等全部缺陷 |
| **干净打包与离线测试** | 预打包 `ShellCrash.tar.gz` 混入 `README.md` 且容易残留过期文件 | 重写 `sync_pkg.sh` 从零干净构建 `ShellCrash.tar.gz`（保留 `cn_ip.txt`/`cn_ipv6.txt`，剔除 `README.md` 并归零 `0:0` 属主）；配套 24 套离线回归测试覆盖全部安全与逻辑不变量 |

## V2 全仓逐行深度审计记录

1. **Telegram Bot 认证绕过与 Tar-Slip 防护**：
   - `scripts/menus/bot_tg.sh` & `tools/tg_bot.sh`：启动校验 `TG_CHATID` 为非空整数（含负数群组）及非空 `TG_TOKEN`；`getUpdates` 强制 `limit=1`，通过 `extract_chat_id()`（优先 `jq`，无 `jq` 回退匹配正文前首个 `"chat":{"id":...}`）防止正文伪造 `"id"` 或多条更新错位越权；`_safe_tar_check()` 检查 `tar -tzf` 与 `tar -tvzf`，拦截绝对路径、`../` 路径穿越及符号链接/硬链接/设备节点；全部请求移除硬编码 `-k` 并统一做 JSON 转义。
   - `scripts/menus/bot_tg_bind.sh`：校验 Bot Token 格式，修复贪婪正则误抓 `chat_ID`，支持负数群组 ID。
2. **任意命令执行与注入面清零**：
   - `scripts/start.sh` & `scripts/menus/task_cmd.sh`：彻底删除通配符 `*) "$1"` 任意命令执行入口，改为严格命令白名单（`start.sh` 补齐 `start_firewall` 合法动作）。
   - `scripts/libs/set_config.sh` + 全部菜单写入点（`2_settings.sh`、`6_core_config.sh`、`7_gateway.sh`、`8_tools.sh`、`9_upgrade.sh`、`dns.sh`、`fw_filter.sh`、`providers.sh`、`subconverter.sh`、`core_tools.sh`）：采用 POSIX 单引号安全写入函数 `setconfig_quote()`，防止 URL/密码中 `&`/`;`/单引号/`$(...)` 在 `source ShellCrash.cfg` 时触发命令执行。
   - `scripts/menus/9_upgrade.sh` & `scripts/menus/override.sh`：修复 `awk '{print $'"$num"'}'` 命令注入；`5_task.sh`、`logger.sh`、`providers_*.sh` 以 `ENVIRON` awk 替代高危 `sed "/$var/d"`；`ddns.sh` 过滤 UCI 引号/换行注入；`install.sh` / `install_en.sh` / `set_profile.sh` 严格校验 `my_alias` 标识符。
3. **全链路 TLS Fail-Closed 与网络边界加固**：
   - `web_get.sh`、`web_get_curlbar.sh`、`web_get_lite.sh`、`web_json.sh`、`local_sub_convert.sh`、`providers_*.sh`、`clash_modify.sh`、`singbox_modify.sh`、`8_tools.sh`、`bin_update.yml`：全部统一为仅显式 `skip_cert=ON` 才跳过证书校验；修复 `web_get.sh` 在 curl 8.x 下代理认证/含空格 UA 分词失败及重试直连残留代理环境变量问题。
   - 纯净模式（`firewall_area=4` 且 `public_support != ON`）下将 Clash DNS 与 Sing-Box `dns-in` / `redirect-in` / `tproxy-in` 均收敛至 `127.0.0.1`；公网防火墙拦截端口扩展覆盖 `$dns_port,$redir_port,$tproxy_port`（带 `set -u` 安全回退）；修复 `8_tools.sh` `stop_iptables()` 清理 IPv6 SSH 转发规则时误用 `iptables` 而非 `ip6tables` 的漏洞。
4. **全链路自有仓库供应链与 CI 修复**：
   - `scripts/libs/web_get_bin.sh`：修复新装默认空 `url_id` 导致 `bin/*` 误拉 `@dev` 而非 `@update` 的缺陷。
   - `rules/clash_providers/*.yaml` & `rules/singbox_providers/*.json`：14 份规则模板下载 URL 100% 迁至 `Siu-Leung/ShellCrash@update/bin/ruleset/{mrs,srs}/`（保留 Nano 模板的 `bin/geodata/`）；`bin_update.yml` 每日构建发布全套 `.mrs`（含 `applications.list`、`ads.mrs`、`googlefcm.mrs`、`steam-cn.mrs`）与 `.srs`。
   - 全部 6 个 GitHub Actions 工作流收敛为最小权限（移除 `write-all`）、将 `${{ inputs.* }}` 改经 `env:` 隔离防脚本注入、修复 jsDelivr 缓存刷新误剥 `bin/` 前缀、修复 `core_auto_update.yml` `gz` 构建漏写 `bin/version`、三次推送失败显式报错，并将 `docker.yaml` 触发分支切至 `dev`；`docker/compose.yml` 与 `docker/README.md` 改为本地自建镜像。
5. **关键逻辑与兼容性 Bug 修复**：
   - 修复 `init.sh` 空 `$shtype` 破坏脚本 shebang 与正文、缺 `version` 读取及 `dns_direct_domains.list` 迁移。
   - 修复 `check_geo.sh` 误引号 `"$find_para"` 导致每次启动重复下载 GeoData、`task_cmd.sh` `update_scripts` 无法解析纯文本 `version`、`fw_nftables.sh` `$$vm_ipv4` 笔误、`fw_filter.sh` `add_ip` 误查 `mac` 文件、`singbox_modify.sh` 与 `clash_modify.sh` 认证/密钥转义及 `dns_protect=OFF` 失效、`sb_inbounds.sh` 尾部多余逗号、`local_sub_convert.sh` UTF-8 BOM 剥离与流式 Base64 解码、`2_settings.lang` / `menu.lang` 英文缺失键同步。

## V3 复核与发布门禁加固（对应第三方复核清单）

1. **修复有效 Mihomo 直链订阅误拒（S1）**：`clash_config_check.sh` 与 `singbox_config_check.sh` 函数末尾显式 `return 0`，杜绝未设 `url_type` 时被误判校验失败；`core_config.sh` 修正备份替换判断逻辑，仅在落盘成功后提示成功。
2. **Telegram 群组操作者鉴权（T1）**：`bot_tg.sh` 与 `tools/tg_bot.sh` 新增 `extract_from_id()` 与 `is_authorized_event()`——私聊模式同时核验 `chat.id` 与 `from.id`，群组模式（负数 `TG_CHATID`）必须显式配置 `TG_ADMIN_IDS` 管理员白名单，否则默认拒绝一切群组管理操作。
3. **升级事务化与内核回滚（U1 / U2 / 信任边界）**：
   - `set_config.sh` 新增纯数据解析函数 `load_version_file()`（彻底替代对远端下载 `bin/version` 的直接 `source`）及 `safe_tar_check()`、`ensure_safe_tmpdir()`。
   - `9_upgrade.sh` 与 `task_cmd.sh` 脚本升级改为“先暂存校验 Tar-Slip 与关键脚本语法 -> 备份现用脚本 -> 切换并校验 -> 失败自动回滚并恢复服务运行态”。
   - `core_tools.sh` 与 `task_cmd.sh` 内核升级改为先验候选二进制与现用配置、备份旧归档至 `$TMPDIR/core_bak`，启动失败时调用 `core_rollback()` 自动回滚。
4. **运行态细节修复**：
   - `shellcrash.service` 与 `start.sh` 移除 systemd `ExecStart` 中会被当字面参数传入的 `>/dev/null`（由 `StandardOutput=null` 接管）。
   - `singbox_modify.sh` `sb_convert_domain_rules()` 修复裸 `*` 误转为 `.*` 破坏 Fake-IP 的缺陷（改为 `^[^.]+$` 匹配单标签主机名），并统一做合法 JSON 双反斜杠转义及 `+.stun.*.*` 混合通配转换。
   - `local_sub_convert.sh` 改为暂存目录拉取并校验通过后再原子提交 `$CRASHDIR/providers/`，单源临时拉取失败自动保留上次有效缓存并告警。
   - `menu.sh` 将 `crash doctor` 提前到 `get_config.sh` 之前执行以确保严格只读；`task_cmd.sh` 数值任务透传真实退出码；`9_upgrade.sh` 移除已下线的 `Clash` 旧内核菜单项。
5. **发布门禁与 CI 治理（R1 / R2 / R3 / D1）**：
   - 版本号推进至 `1.9.7-hardened.1`，`bin_update.yml` 同步清理旧 `clash_v=`、生成 `bin/SHA256SUMS` 并同时刷新 `@dev` 与 `@update` 的 jsDelivr 缓存。
   - 删除含注入风险或失效的 `test.yaml`、`release_new_version.yaml`、`docker_readme_push.yaml`；`core_easy_update.yaml` 补齐 `singbox` 的 `tar.gz` 构建；`update_singbox_core.yaml` 按实际检出 ref 记录版本；将推送锁下沉至 `push_to_git` 作业级消除嵌套并发死锁风险；`docker.yaml` 在未配置 Docker Hub Secrets 时降级为本地构建校验；新增 `ci.yml` 在每次推送 `dev` 时自动运行 POSIX `sh` / BusyBox `ash` 语法检查、全套离线回归测试与 `ShellCrash.tar.gz` 字节一致性核验。
   - 明确区分 **CI 构建时取材上游**（MetaCubeX、SagerNet、reF1nd、DustinWin、Zephyruso、Alpine/s6）与 **运行时本仓库分发**（`Siu-Leung/ShellCrash@dev` & `@update`）。

## V4 实机与全量故障注入复核修复（`1.9.7-hardened.2`）

1. **损坏备份恢复保护（`2_settings.sh`）**：先以 `safe_tar_check` 校验并在隔离暂存目录解包核验 `ShellCrash.cfg`，通过后才备份并切换现用配置，杜绝损坏备份清空配置却误报“已还原”。
2. **统一事务化脚本升级与字节幂等配置（`set_config.sh` / `init.sh` / `9_upgrade.sh` / `task_cmd.sh` / `core_tools.sh`）**：
   - `setconfig` 在键值已唯一存在且完全一致时零改写返回，`init.sh` 保留已有配置字段，确保同版本重装/覆盖时 `ShellCrash.cfg` 字节 100% 不变。
   - 新增统一事务升级函数 `apply_script_upgrade()`：子 Shell 运行 `init.sh` 捕获 `exit`、安装 `INT/TERM` 回滚陷阱、校验 `start.sh stop/start` 状态、失败时字节级还原旧脚本与旧配置并清理全部新增残留文件。
   - `setscripts()` 严格检查 `getscripts` 返回值不再误报成功；`getdb()`/`dbdir()`/`setdb()` 先暂存校验面板压缩包再原子替换；任务 `111`/`112`/`113` 均在版本或 Geo 下载失败时返回非零。
3. **内核配置与 Sing-BoxR 兼容性修复（`clash_modify.sh` / `local_sub_convert.sh` / `providers_singbox.sh` / `singbox_modify.sh`）**：
   - `clash_modify.sh` 修复 `proxies: []` 误生成空 `- ` 节点导致 Mihomo 启动报 `proxy 0: missing type` 的缺陷，并对 YAML flow DNS 列表加单引号兼容 `https://[IPv6]:port` DoH。
   - `local_sub_convert.sh` & `providers_singbox.sh` 将 Sing-BoxR 节点 `include`/`exclude` 筛选移至 `urltest` 出站对象（修复 `providers[0].include/exclude: unknown field`）；对标准版 `singbox` 提前明确提示不支持 Sing-BoxR provider 模板；`local_fallback_cached_provider` 扩展支持 `.json` 缓存；合并后额外运行 `CrashCore check` 校验；`singbox_modify.sh` 将 `doh://`/`dot://` 归一化为 `https`/`tls`。
4. **菜单校验与本地化修复（`dns.sh` / `2_settings.sh` / `7_gateway.sh` / `8_tools.sh` / `9_upgrade.sh` / `ddns.sh` / `menu.sh`）**：
   - `dns.sh` 严格校验 IPv4 八位组 `0-255`、保存前拦截与本机接口重叠的 Fake-IP 网段并补齐全套英文翻译。
   - `2_settings.sh` 端口冲突检查覆盖 `tproxy_port`（`redir_port+1`）并修复非法语言/布局选项行为；`7_gateway.sh` 取消关闭 WAN 防火墙不再写盘；`ddns.sh` 拒绝越界序号；`8_tools.sh` / `9_upgrade.sh` 取消输入不再污染会话变量并移除误导性 `stable`/`master` 选项；`menu.sh` 补齐 `crash doctor` 英文帮助说明。

## 允许的外发通信范围

- **用户原始订阅源**：本地拉取引擎仅直连用户自己配置的订阅 URL，绝不发送给任何第三方转换服务。
- **本仓库可控源**：`raw.githubusercontent.com/Siu-Leung/ShellCrash`、`cdn.jsdelivr.net/gh/Siu-Leung/ShellCrash`（脚本走 `dev`，自编译内核/面板/GeoData/规则集走 `update`）。
- **用户显式配置的推送渠道**：`api.telegram.org`（自建 Bot）、PushDeer、Pushover、PushPlus（HTTPS）、自建 Bark / Gotify / SynoChat。
- **核心运行必需探测**：DoH/DNS 与连通性探测（`gstatic.com/generate_204` 等）。

## 开发、同步打包与离线回归测试

实际安装与在线更新拉取的是仓库根目录的 **`ShellCrash.tar.gz`**。修改 `scripts/`、`public/` 或 `rules/` 后务必执行：

```sh
sh sync_pkg.sh                                                       # 干净重建 ShellCrash.tar.gz
for t in tests/test_*.sh tests/clash_geodata.sh; do sh "$t" || exit 1; done  # 运行全部 24 套离线回归测试
```

所有测试脚本均兼容无 `ripgrep`（自动回退至标准 `grep -E`）的纯 Linux 环境。

## 1.9.7-hardened.6：证书校验拆分（修复节点"跳过证书"被强制关闭）

此前 `skip_cert` 一个开关同时控制"项目文件下载"和"所有节点的 `skip-cert-verify`/`insecure`"。
默认 `OFF` 时，订阅里本来标了跳过证书的自签节点会被强制改成校验，导致连不上；证书有问题的订阅也拉不下来。现拆为三项：

| 开关 | 管什么 | 默认 | 可选 |
|---|---|---|---|
| `skip_cert` | 项目文件下载（内核/规则/面板/脚本/TG） | `OFF` 严格 | `ON` 跳过 |
| `sub_tls` | 订阅拉取（本地转换 + 直链配置） | `auto`：先严格，失败后跳过证书重试并记日志 | `strict` / `skip` |
| `node_tls` | 节点自身 TLS | `follow`：订阅写什么用什么，不改写 | `skip`（原项目行为）/ `verify` |

- 兼容：老配置只有 `skip_cert=ON`（原项目默认）且未设置 `node_tls` 时，节点按 `skip` 处理，升级后行为不变。
- 日志只记录订阅主机名，不记录账号与 token。
- BusyBox wget / OpenWrt uclient-fetch 分支也遵循证书策略。
- 菜单：功能设置 → 4) 证书校验（文件/订阅/节点）。
- 已知限制：内核自己拉取的 `type: http` / `remote` 订阅（非本地转换模式）由内核校验证书，脚本无法放行，与原项目相同。

## 1.9.7-hardened.7：独立复测问题修复（BusyBox/uclient、降级判定、节点策略固化）

| 问题 | 修复 |
|---|---|
| P1：Alpine BusyBox 1.37 `wget --help` 不列 `--no-check-certificate` 但实际可用，脚本只看帮助文案，`sub_tls=auto/skip` 对自签订阅失效 | 新增 `wget_nocheck_supported`（`set_proxy.sh`）：帮助里有就用；没有时实测该选项，只有明确报 `unrecognized option ... no-check-certificate` 才判定不支持。`web_get.sh` / `web_get_lite.sh` / `web_json.sh` / `bot_tg.sh` / `tools/tg_bot.sh` 统一使用 |
| P1：旧配置只有 `skip_cert=ON`（有效节点策略为 `skip`），在菜单里切换项目文件开关会把节点策略悄悄变成 `follow` | 菜单切换前先把当前有效 `node_tls` 写入配置；`init.sh` 升级时对“`skip_cert=ON` 且无 `node_tls`”的旧配置固化 `node_tls=skip` |
| P2：`sub_tls=auto` 把普通 HTTP 错误（如 `http://` 503）当证书错误降级 | 只在确认是 HTTPS 证书校验失败时降级：curl 退出码 51/60/77/83/90/91，GNU wget 退出码 5，BusyBox/uclient 报错含 `certificate`/`x509`；非 `https://` 地址只拉一次，不存在降级 |
| P3：`skip_cert=invalid` 时 doctor 显示“校验已关闭”，实际下载仍严格 | doctor 与下载器共用 `tls_policy.sh` 的有效值计算；无效值提示“已按严格校验处理”，`sub_tls`/`node_tls` 无效值同样告警 |
| 补充：原生直链配置里 `node_tls=skip` 只替换已有的 `false`，没写字段的节点不会跳过（`.4` 起就存在） | Clash：`tls_yaml_force_skip` 给缺字段的 flow/block 节点补 `skip-cert-verify: true`（带行尾注释或跨行的 flow 节点保持原样）；Sing-Box：`tls_json_force_insecure` 给缺 `insecure` 的 `tls` 块补 `true`（`format` 会省略 `false`，旧替换实际无效） |
| 附带：BusyBox/uclient 分支此前不发送 UA | 改为 `-U` 传递，并按代理 on/off 各试一次 |
| 自审附带：无 `curl` 的 Alpine（BusyBox `wget` 不支持 `--no-proxy`）与 OpenWrt（`uclient-fetch` 不支持 `--header`）在 `_upg_check_service_ready` / `start_wait.sh` / `web_json.sh` 会报错回滚或空等 29 秒 | 按实际能力选择 `-Y off` / `--no-proxy`，`uclient-fetch` 无 `--header` 时按无密码响应或 `HTTP error 401` 判定控制器已监听就绪；JSON POST 改用通用 `--post-data` |

- 验证：真实 Alpine 3.21（BusyBox 1.37 wget）与 OpenWrt 23.05.5（uclient-fetch）容器内对 badssl.com 自签/过期证书、有效证书、HTTP/HTTPS 503 逐项实测，并在容器保守模式下完成 `.4/.6 → .7` 与无 `curl` `.7 → .7` 真实 Mihomo 运行态升级验证；真实 Mihomo / Sing-Box 对补写后的原生配置 `-t` / `check` 通过，并用本地自签 Trojan 服务端完成 `node_tls=skip` / `follow`（未标字段与已标跳过）端到端转发验证；新增 `tests/test_tls_policy.sh`。
- 仍未覆盖：真实 OpenWrt 硬件（procd/防火墙/路由）、完整 `systemd` 宿主的 `.4/.6 → .7` 运行态服务升级；内核自己拉取的 `type: http` / `remote` 订阅证书仍由内核校验。

## 1.9.7-hardened.8：全平台开箱即用兼容加固（OpenWrt / Alpine / 旧版 Linux / 测试夹具）

| 平台场景 | 原有限制 / 隐患 | 加固方案 |
|---|---|---|
| 原生 OpenWrt 22.03/23.05+（默认无 `base64` / `openssl`） | `local_b64_decode` 与 `gen_base64` 仅调 `base64` / `openssl`，全新刷机的 OpenWrt 无法解码 Base64 机场订阅，也无法生成分享链接或随机密钥 | 依次回退 `busybox base64` → OpenWrt 内置 `ucode`（`b64dec` / `b64enc`）→ 76 字节切行 + `LC_ALL=C awk` 纯流式编解码兜底，零外部包依赖 |
| 原生 OpenWrt（默认无 `od`） | `_upg_check_service_ready` 用 `od` 识别 ELF，OpenWrt 缺 `od` 时静默跳过本地控制器 API 就绪核验 | 优先用全平台自带的 `dd` 读取前 4 字节比对 `\177ELF`，保留 `od` 兜底 |
| `install.sh` / `install_en.sh`（Alpine / OpenWrt / CentOS 7） | 仅在 `wget --version` 成功时才处理 `SKIP_CERT=1` 且强加 `--show-progress`：Alpine/OpenWrt 上 `SKIP_CERT=1` 失效，CentOS 7 旧版 GNU `wget 1.14` 报未知选项退出 | 改为按 `--help` 与实测能力分别探测 `--show-progress`、`--max-redirect` 与 `--no-check-certificate`，超时统一用 `-T 5`，临时文件遵循 `${TMPDIR:-/tmp}` |
| OpenWrt `procd` / Alpine `OpenRC` 首次启用本机透明代理 | `shellcrash.procd` 与 `shellcrash.openrc` 在执行 `bfstart.sh` 之前读取 `/etc/passwd` 判断 `shellcrash:x:0:7890`，导致首次启动以 `root`(GID 0) 运行产生流量死循环；且无 `useradd` 时写入的 6 字段 `passwd` 缺登录 shell | 统一改为先运行 `bfstart.sh` 再读取 `shellcrash:x:0:7890`；`bfstart.sh` 补齐标准 7 字段 `/etc/passwd`；`init.sh` 安装 `procd`/`openrc` 脚本时同步替换真实 `$CRASHDIR`；`openrc` 后台 `afstart.sh` 关闭标准流 |
| MIPS 路由器 / `dash` / 缺 `hexdump` 环境 | `check_cpucore.sh` 使用非标准 `echo -n I | hexdump -o`，在 `dash` 或无 `hexdump` 系统误判大小端；`web_save.sh` / `web_restore.sh` / `dns.sh` / `doctor.sh` 存在 GNU `wget` 参数假设 | `check_cpucore.sh` 改用 `mipsel` 匹配 + `printf` + `hexdump`/`od`/ELF 头兜底；`web_save`/`dns` 兼容 BusyBox `-Y off` 与 `--post-data`；`doctor.sh` 按等价实现汇报工具链状态 |
| 任意 `TMPDIR` 与无 `geo/` 测试环境 | `test_webget_curl_exit.sh` 的 `rm` 白名单写死 `/tmp/webget_res*`；`real_core_matrix.sh` 缺 `geo/` 时产生 `cp` 报错噪声 | `test_webget_curl_exit.sh` 兼容自定义 `TMPDIR`；`real_core_matrix.sh` 对可选 `geo/*` 判存静默跳过；新增 `tests/test_cross_platform.sh` |

## 1.9.7-hardened.9：OpenWrt 面板保存/恢复、升级事务与跨平台边界修复

| 问题 | 修复 |
|---|---|
| OpenWrt 22.03/23.05 默认 `uclient-fetch` 缺少 `--header`/`--method`/`--body-data`，导致面板选择 `get_save` 失败、`put_save` 未发请求却假返回成功 | 新增受限本机回环实现 `scripts/libs/panel_http.sh` + `scripts/libs/panel_response.uc`：仅放行 `http://127.0.0.1:<port>/...`，通过 `ucode` 限时派生 `busybox nc` 并从 stdin 管道发送请求与 Bearer 头（不入参、不落日志），严格校验 HTTP 状态码、`Content-Length` 与 chunked 响应；`curl` 显式加 `-q` 忽略 `.curlrc` 防重定向绕过；无 `curl`/GNU `wget`/本机回退时严格返回非零，不再假成功；`web_restore` 聚合任意单组失败并保留极简 BusyBox `wget --header` 兼容 |
| 运行态升级事务：`start.sh stop` 吞掉 systemd/procd/OpenRC/s6 停服失败；`pending` 写入前无原子锁可被并发清理；停服后写 `pending` 前遭强杀无法自动恢复；健康检查在缺少核心文件时可能假成功；回滚不覆盖服务模板及新建配置 | `scripts/start.sh` 传播服务管理器停服失败并阻止继续删核心；`scripts/libs/set_config.sh` 以原子 `mkdir` 互斥并拒绝清理已有事务，先完整备份（含白名单内单个系统服务文件）并原子 `mv` 发布非空 `pending` 再停服；回滚兼容旧事务、尽量保留权限、清理初始化新建配置并恢复服务文件（systemd 同步 `daemon-reload`）；非 `firewall_area=5` 模式要求存在运行中 `CrashCore`，旁路模式按专用网关路由核验 |
| Base64 与 `ucode` 边界：纯 AWK 解码接受 `====`/`AA=A` 等非法 padding；有 `ucode` 但缺 `fs` 模块时直接报 255 不回退；`ucode` 写盘失败误报成功；`gen_random` 管道错误未传播 | `local_b64_decode` 解码前逐字节校验字符集与 padding 位置（保留标准/URL-safe/无 padding/中文及历史单缺填充 `TQ=`），校验 `ucode` `fs` 模块可用性及 `fs.writefile()` 写入字节数；`gen_random` 私有临时目录分阶段校验随机字节与输出编码，修复 `uuencode` 多行截断；`doctor.sh` 同步按 `fs` 可用性报告 `ucode` |
| `init.sh` 安装 procd/OpenRC 服务模板时直接 `sed` 替换 `$CRASHDIR`，含空格/`&`/`%` 的路径会破坏回退赋值或静默留默认值 | 新增 `scripts/libs/service_template.sh`（`install_service_template`）：校验路径无换行、经 `quote_cfg_val` 生成单引号字面量并用 `awk` 精确替换、`sh -n` 校验后原子替换目标，失败时保留原服务并返回非零；`shellcrash.procd` 同步给路径加引号 |
| `tests/real_core_matrix.sh` 传相对内核目录时在临时目录生成失效软链 | 入口先将 `$1` 解析为绝对路径 |

- 验证：新增 4 套回归（`test_panel_uclient.sh`、`test_upgrade_transaction.sh`、`test_b64_regressions.sh`、`test_service_template.sh`），全量 **21 套**离线回归、`real_core_matrix.sh`（含相对路径传参，ARM64 Mihomo / Sing-Box / Sing-BoxR）与双 Shell 语法检查通过；使用 OpenWrt 22.03.7 / 23.05.5 官方 rootfs 用户态工具（`uclient-fetch`、`ucode`、`busybox`）实测面板 GET/PUT/Bearer/chunked 与 Base64 有无 `fs` 模块场景。
- 已知边界：POSIX shell 升级事务不含跨目录 `fsync`，不能保证突然断电持久化；正在运行中的旧版升级代码需升级完成后新逻辑才生效；真实 systemd 宿主、真实 OpenWrt 硬件 `procd`/防火墙/透明代理未在离线测试中直接执行。

## 1.9.7-hardened.10：安装第一步语言选择与离线安装目录中文修复

| 问题 | 修复 |
|---|---|
| 从仓库英文首页运行 `install_en.sh` 时全程硬编码英文，安装目录选择无中文；而离线解压至 `/tmp/SC_tmp` 运行 `init.sh` 时，`set_crashdir.sh` 未加载 `tui_layout.sh`/`common.sh` 且因 `$language` 为空跳过 `set_crashdir.lang`，导致安装目录选项空白 | `install.sh`、`install_en.sh` 与 `scripts/menus/set_crashdir.sh` 统一将**第一步**改为选择语言（`1) 简体中文` / `2) English`，亦支持环境变量 `language=chs\|en` 预置），选定后全程按所选语言显示安装目录、别名与提示并写入 `configs/i18n.cfg`；`set_crashdir.sh` 补齐离线阶段 TUI 函数与语言包加载；`userguide.sh` 在 `configs/i18n.cfg` 已存在时直接复用，不再重复询问语言 |
| 仓库主页中文文档入口不够醒目，`update` 分支未同步 `README_CN.md`，`error_down` 链接末尾缺少颜色复位 | `README.md` 顶部加粗突出 `README_CN.md` 入口并补全 `/tmp/SC_tmp` 离线安装命令；`bin_update.yml` 同步 `README.md` / `README_CN.md` / `LICENSE.txt` 至 `update` 分支；`install.sh` / `install_en.sh` 链接末尾补齐 `\033[0m` |

## 1.9.7-hardened.11：上游社区高质量修复审计移植与内核构建流水线加固

| 来源 / 问题 | 安全适配与修复 |
|---|---|
| 上游 PR `#1406`：`web_save` 将 `/proxies` 整段 JSON 塞进 shell 变量并 `echo \| sed`，节点数多时触发 `Argument list too long`（`ARG_MAX`），且未正确处理 JSON 转义与原子落盘 | 移植流式 `LC_ALL=C awk` RFC 8259 JSON 状态机与同目录原子暂存替换至 `scripts/libs/web_save.sh`，同时完整保留本分支 `127.0.0.1` 回环校验、`secret` 头注入拦截、`curl -q` 防 `.curlrc` 重定向绕过、OpenWrt `panel_http.sh` + `panel_response.uc` 回退与极简 BusyBox `wget --header` 兼容；为避免与本分支 `web_restore.sh` 转义逻辑叠加导致双重转义，对 `name` 与 `now` 均做 `strict_line=1` 解码，并补齐 `web_restore.sh` 对 `\t`/`\b`/`\f` 的 JSON 转义 |
| 上游 PR `#1395`：`fw_ipv6_watch.sh` 前台 `sleep 30` 阻塞 BusyBox `ash` 的 `TERM` 信号响应，`stop_ipv6_watch` 未等旧进程退出即删 PID 文件导致孤儿监听进程叠加 | 改为后台 `sleep 30 &` + `wait "$ipv6_watch_sleep_pid"` 可中断轮询，退出钩子清理休眠子进程，`stop_ipv6_watch` 等待最多 5 秒并在超时后 `kill -9` 回收后再删 PID 文件 |
| 上游 PR `#1399`：Tproxy 模式下若启用 `rp_filter=1` 与 `src_valid_mark=1`（如 WireGuard 环境），内核会将打标后的局域网流量误判为 martian source 丢弃 | 在 `scripts/starts/fw_start.sh` 仅对非纯净模式（`firewall_area != 4`）的 `Tproxy` 关闭可写 `/proc/sys/net/ipv4/conf/*/src_valid_mark` 与 `rp_filter`，严守纯净模式不改宿主机 sysctl 边界 |
| 上游 PR `#1402`：`yamls/user.yaml` 中自定义 `ipv6: false` 不会从 `set.yaml` 去重，且原 `^$char` 匹配可能误删同前缀键 | `scripts/starts/clash_modify.sh` `merger_yaml()` 补入 `ipv6` 并收紧为 `^${char}[[:space:]]*:` / `^${char}:` 精确键匹配 |
| 上游 PR `#1410`：小米万兆/7000 `snapshot_init.sh` `tproxyfix()` 直接注释 `sysctl` 导致 `/etc/init.d/qca-nss-ecm` 留下空 `if ... then ... fi` 语法错误 | 改为将 `qca-nss-ecm` 与 `/etc/sysctl.d/qca-nss-ecm.conf` 中的 `bridge-nf-call-ip*tables` 改写为 `=0`（并修复已被旧版误注释的行），保持脚本语法有效 |
| 上游 PR `#1398`：从旧版升级的设备若 `/etc/passwd` 残留 6 字段 `shellcrash:x:0:7890:::`，Debian `util-linux su` 因空主目录报错 | `bfstart.sh` 精准迁移旧 6 字段记录为锁定 7 字段 `shellcrash:!:0:7890::/nonexistent:/bin/sh`（`init.sh` 同步采用），`shellcrash.procd` / `shellcrash.openrc` / `start_legacy.sh` 统一匹配 `^shellcrash:[x!]:0:7890:` |
| 上游 PR `#1393`：非特权容器内 `tar` 还原构建者 UID 触发 `chown` 失败，且 `check_core.sh` 缺少 `TMPDIR`/`BINDIR` 兜底 | `sync_pkg.sh` 及全部工作流打包统一归零 `--owner=0 --group=0`；`set_config.sh` `apply_script_upgrade()` 与 `9_upgrade.sh` 按支持情况启用 `--no-same-owner`（同时保留严格 `tar` 退出码校验，绝不弱化完整性门禁）；`check_core.sh` 补齐 `TMPDIR`/`BINDIR` 默认回退 |
| CI 核心构建工作流缺陷：`core_easy_update.yaml` 用 `SagerNet/sing-box` 最新版拼 `-reF1nd` 导致 `reF1nd` 滞后时找不到 tag，且单次内核更新未刷新 `bin/SHA256SUMS` | `core_easy_update.yaml` 对 `singboxr` 改为直接查询 `reF1nd/sing-box` tags 最新稳定版并附带 `GITHUB_TOKEN` 鉴权；`update_meta_core.yaml` 与 `update_singbox_core.yaml` 推送时同步刷新并 purge `bin/SHA256SUMS`；`bin_update.yml` 下载增加 `--retry 3 --retry-delay 2` 抵御 GitHub 瞬时 503 |
| 新版 `sing-box >= 1.14.9-reF1nd` 严格校验 `route.rules[].server` 引用的 DNS 标签，`local_sub_convert.sh` 合并模板后尚无运行时 `dns.json` 导致 `CrashCore check` 报 `DNS server not found: dns_proxy` | `scripts/libs/local_sub_convert.sh` 在模板未含 `dns` 段时，预检 `CrashCore check` 临时附带仅用于校验的占位 DNS 文件（含 `dns_proxy` / `dns_direct` / `dns_resolver` / `dns_proxy_server` / `dns_fakeip`），绝不写入最终 `$CRASHDIR/jsons/config.json`，新旧内核双矩阵实测通过 |

- 验证：新增 3 套回归（`test_fw_ipv6_watch_stop.sh`、`test_web_save.sh`、`test_upstream_pr_fixes.sh`），全量 **24 套**离线回归、OpenWrt 23.05.5 / Alpine 3.21 容器实测（含真实 `uclient-fetch` + `ucode` 面板流式大载荷保存与 BusyBox `ash` 信号/语法检查）与新版（`Mihomo v1.19.36` / `Sing-Box v1.14.11` / `Sing-BoxR v1.14.9-reF1nd`）及旧版 `real_core_matrix.sh` 全部通过。


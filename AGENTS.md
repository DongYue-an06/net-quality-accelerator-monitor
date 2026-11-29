# AGENTS.md —— 给 AI 智能体的项目说明书

> 中文 | [English](AGENTS.en.md)
>
> 这份文件写给**要改这个项目、或者要帮用户排查问题的 AI 智能体**（DSH / Claude / Codex / Cursor 等）。
> 人类读者请看 [README.md](README.md) 或 [README.en.md](README.en.md)；想搞懂「为什么这么写」看 [DEVELOPMENT.md](DEVELOPMENT.md)。
>
> 目标：让智能体在**不给用户添麻烦**的前提下读懂这个仓库、改对代码、验完再交。

---

## 1. 一句话定位

一个 Windows PowerShell 5.1 脚本，每 20 秒一轮、同时 ping「网关」和「公网探测点」两条线，把结果写进 CSV；再用日志适配器把「当时哪家加速器在跑、什么状态、哪个节点」拼到同一行上。分析报告据此判断卡在哪一跳。

**它不解决的问题**：不测游戏服务器那一段、不做带宽测速、不替代抓包。

---

## 2. 硬约束（违反就是错的，不要"优化"掉）

| 约束 | 理由 |
|---|---|
| **PowerShell 5.1 语法兼容** | 目标用户是「系统自带 PowerShell」，不能要求装 7 |
| **`.ps1` 必须 UTF-8 带 BOM；`.bat` 必须 GBK 936；`.md` 无 BOM** | 5.1 读无 BOM 的 UTF-8 会按 GBK 解析，中文路径直接崩 |
| **交付前必须**：语法解析 0 错 + `PSScriptAnalyzer` 恰好 **11 条**基线 | 见 §6 |
| **不要加 `PSScriptAnalyzerSettings.psd1` 之类配置文件** | 项目约定：问题在代码里解决，不靠压警告 |
| **不要写死任何绝对路径** | 开源项目，别人机器不一样；日志路径已改成自动发现 + `_路径缓存.txt` |
| **不要用 `Start-Job` 做长任务** | 后台作业随父进程退出而死；要用 `Start-Process -PassThru` |
| **不要按命令行特征 `Stop-Process`** | 筛选字符串就在自己命令行里，会把自己一起杀掉（表现为 `exit code 4294967295`、无输出） |
| **不要动 `项目记录.md` 里的历史数字** | 那是当时的真实记录；要更正就在新条目里说明 |
| **改完必须重启后台监控** | 否则跑的还是旧代码（曾因此 67 分钟数据全空） |

---

## 3. 目录与文件职责

```
网络质量与加速器监控.ps1   主脚本（约 4,200 行，单文件，无依赖）
网络质量与加速器监控.bat   菜单入口（GBK），调用上面这个 .ps1
请双击网络质量与加速器监控bat文件使用.txt   新手引导（纯文本，跟着压缩包发；改包内容时别忘了它）
采集加速器日志.ps1/.bat    辅助工具：把某家加速器的日志捞出来，便于写新适配器
加速器适配\*.ini           16 家厂商的日志读取规则（一个厂商一个文件，纯文本）
README.md / README.en.md   中文 / 英文说明
AGENTS.md                  本文件（硬约束 / 约定 / 坑 / 加适配器四步法）
DEVELOPMENT.md             开发文档：架构、每轮生命周期、判定规则全表、性能账本、设计取舍、常见改动 SOP
CHANGELOG.md               版本历史（从台账抽出的版本标题）
项目记录.md                开发台账：每个版本「改了什么 / 为什么改 / 怎么验证 / 结果」
加速器适配指南.md          新适配器的适配与验收步骤
诊断工具\                  本机诊断脚本（**不进开源版本**，被 .gitignore 排除）
```

**运行时产物（不进版本库）**：`网络监控.csv`（21 列原始数据）、`运行日志.txt`、`历史报告\`、`加速器适配\_路径缓存.txt`、`加速器适配\_节点缓存.txt`、`探测目标.txt`。

---

## 4. 入口与参数

```powershell
-param -Action <字符> [-WanIp <IP>]
```

| `-Action` | 作用 | 耗时 |
|---|---|---|
| `Status` | 打印此刻状态（`[3]`） | ~6 秒 |
| `Report` | 生成分析报告（`[4]`），会按**当前规则**重算判定 | ~3–6 秒 |
| `Detect` | 探测加速器 / VPN 与接管方式（`[6]`） | **~15–19 秒**（要扫进程模块表，故意用时间换准确率） |
| `Start` / `Stop` | 后台起 / 停采样；`Stop` 会顺带存档报告 | 快 |
| `Run` | 后台监控本体（由 `Start` 拉起，**不要手动长跑调试它**） | 常驻 |
| `Ensure` | 巡检：没在跑就拉起；在跑但数据 >6 分钟没更新就判假活、先停再拉 | 快 |
| `Autostart` | 开 / 关开机自启（写 `HKCU\...\Run`） | 快 |
| `History` | 翻看 `历史报告\` | 快 |
| `Toggle` | 菜单用的开关 | 快 |

`-WanIp` 只在显式指定探测目标时用；否则顺序是：`-WanIp` → `探测目标.txt` → 自动挑一个能响应的公网 IP。

---

## 5. 数据格式（别猜，照这个来）

**`网络监控.csv`（21 列，顺序固定，按列名迁移）**

```
时间,网关_平均ms,网关_抖动ms,网关_丢包,网关峰值ms,
公网_平均ms,公网_抖动ms,公网_丢包,公网峰值ms,同步尖峰,
判定,加速状态,加速游戏,加速节点,出口IP,
节点推断,节点IP,节点归属,区服,节点进程,探测路径
```

- `判定` 是**写入当时**用当时规则算的；报告每次按当前规则重算，但 CSV 原文不改。
- `探测路径` = `隧道` / `直连`，由 `Find-NetRoute` 实测（**不是**按加速模式倒推）。
- 一个包都没回来时，延迟/抖动/丢包写 `0/0/0`，判定写 `无法探测`。

**`加速器适配\<厂商>.ini` 的键**（`key=value`，`#`/`;` 开头是注释，键名小写）

| 键 | 含义 |
|---|---|
| `name` | 显示名 |
| `process` | 主进程名，**可用 `|` 分隔多个**（如 `GuGuai.exe|gglauncher.exe`） |
| `whenproc` | 辅助进程名：只在加速期间存在的进程（UU / 逍遥用这个） |
| `logname` | 日志文件名通配（如 `socket-*.log`）；**不写就不猜日志** |
| `logpath` | 人工覆盖路径，**一般不用写**（默认自动发现 + 缓存） |
| `on` / `off` | 状态判据正则：最后一条 `on` 比最后一条 `off` 晚 = 在加速 |
| `begin` | 字段扫描的上界，命中即停止回溯（和 `on` 相同可省略） |
| `game` / `region` / `node` / `server` / `mode` / `egress` | 各字段的取值正则，**取第 1 个捕获组** |

**ini 文件编码：UTF-8 带 BOM + CRLF。** 读取用的是 `[System.IO.File]::ReadAllLines()`（不带编码参数），它按 UTF-8 解码并自动剥离 BOM；**没有 BOM 的中文 ini 会被 .NET 当 UTF-8 硬解，中文注释和名称直接变乱码**。

---

## 6. 验证流程（每次改代码都要走）

```powershell
# 1) 语法解析
$err=$null
[void][System.Management.Automation.Language.Parser]::ParseFile('网络质量与加速器监控.ps1',[ref]$null,[ref]$err)
$err.Count    # 必须是 0

# 2) 静态检查（先 Import-Module，再 -Path；用 -Settings 传 psd1 会假清零返回 0 条）
Import-Module "$env:USERPROFILE\.vscode\extensions\ms-vscode.powershell-*\modules\PSScriptAnalyzer\*\PSScriptAnalyzer.psd1" -Force
(Invoke-ScriptAnalyzer -Path '网络质量与加速器监控.ps1').Count   # 必须是 11
```

**11 条基线**（不是要修的目标，是已知的三类）：

| 规则 | 条数 | 为什么留着 |
|---|---|---|
| `PSAvoidUsingWriteHost` | 4 | 彩色控制台菜单必须用 `Write-Host`，改成 `Write-Output` 就没颜色了 |
| `PSReviewUnusedParameter` | 5 | 该规则的假阳性（参数确实在用） |
| `PSUseShouldProcessForStateChangingFunctions` | 2 | `Start-Monitor` / `Stop-Monitor` 是本机脚本，不需要 `-WhatIf` |

3) 改完必须 **重启后台监控**（`-Action Stop` 再 `-Action Start`），并跑一遍 `-Action Status` 确认没坏。

---

## 7. 加一个新的加速器适配器（最常见的贡献场景）

**四步，一步都不能省。**

1. **采样**：让用户把那个加速器**真加速一次**，同时记下「开始 / 停止」两个时间点。
   - 采样必须用 `Start-Process -WindowStyle Hidden -PassThru` 起独立进程，**不能用 `Start-Job`**。
   - 采样脚本要记录：新进程、新驱动、网卡、路由数、默认路由、安装目录文件长度变化。
2. **找日志**：优先装目录内 `*.log`；注意可能是 `.txt`、可能被独占锁（要用 `FileStream + FileShare.ReadWrite` 读）、可能 GBK/UTF-8 混编。
3. **写 ini**：按 §5 的键填；**先对真实日志逐条验正则命中数**（每条应命中 1 次以上、捕获值合理）。
4. **两向验证**：
   - 把日志切到一个 `on` 之后、`off` 之前的副本，放进**真日志目录**并把 mtime 设成最新（`Resolve-AccelLogPath` 的通配符取最新），然后跑 `-Action Status` 看是否 `加速中·<厂商>`。
   - 再用真日志跑一次，看是否 `未加速·<厂商>在跑`。
   - **不要靠改 ini 的 `logpath` 去指副本** —— 这条路实测不生效。

最后更新 `项目记录.md`（四段式）与 `README` 的支持表。

---

## 8. 高频坑（都是实测踩出来的）

| 坑 | 表现 | 正确做法 |
|---|---|---|
| `|` 忘转义 | 正则里 `|` 是"或"，空分支匹配数万处，编辑文本被改烂 | 编辑前一律加「命中恰好 1 处」断言 |
| 锚点只覆盖行首 | 替换后下一行的尾巴被甩到上一行 | 锚点必须覆盖**整行**（连同行尾换行） |
| 变量大小写 | `$N`（换行）被 `$n`（计数）覆盖，换行写成字面 `1`，两行粘连 | 变量名要有区分度，别用单字母 |
| 双引号里的 `$` | 打补丁时 `$PID` / `$PSVersionTable...` 在**生成补丁那一刻**就被展开写进代码 | 生成代码用单引号 here-string |
| 双引号里的反引号吞字符 | 拼接中文文本时 `` `f ``/`` `0 ``/`` `b `` 会被当转义：`f`→换页(0x0C)、`0`→NUL、`b`→退格 —— 文件里表现为「**for** 写成 FF+or」「**0x**80070002 变成 NUL+x…」「.**bat** 变成 BS+at」 | 写中文文本一律用**单引号**字符串 / single-quoted here-string；写盘后扫一遍 `[char]12,0,8` |
| `-f` 里塞 `if` | `-f (if(...){...})` 语法错 | 用 `$(if(){}else{})` |
| `Write-Host` 抓不到 | `& script.ps1 ... | Out-String` 抓不到输出（在 information stream） | 用 `*>&1` 重定向 |
| 用 `git show | -join` 取旧版 | 拼行后语法结构被破坏，量出来的性能是假的 | `cmd /c "git show ... > 文件"` |
| 正在写的日志 | `ReadAllText` 抛 `being used by another process` | `FileStream` + `FileShare.ReadWrite`；区分「读到 0 字节」和「文件真空」 |
| `Start-Job` 长任务 | 父进程一退作业就死 | `Start-Process -PassThru` |
| 计划任务裸 `pwsh.exe` | 注册失败 `0x80070002`（不走 PATH） | 写绝对路径；Store 版要用版本无关别名 |
| `New-ScheduledTaskAction -WorkingDirectory ''` | 报「参数不能为 Null 或空」 | 空的时候干脆不传该参数 |
| `RepetitionDuration=[TimeSpan]::MaxValue` | 任务 XML 超范围报错 | 不写这个参数即无限重复 |
| 非交互模式 | 脚本里 `Read-Host` 直接抛异常 | 加 `-Yes` 之类的开关跳过交互 |
| **按日期轮转的日志** | 路径缓存记住的是 `app_2026-11-27.log` 这种旧文件，它永远还在 → 每天读的都是昨天那份，表现为「明明在加速却显示未加速」 | 命中缓存后**仍要**在同目录按 `LastWriteTime` 再取一次最新（v12.6 修） |

---

## 9. 排查用户问题的固定顺序

1. `-Action Status` —— 看监控在不在跑、最后采样多久前、加速器识别成什么、`探测走` 是隧道还是直连。
2. `运行日志.txt` —— 看「几点起 / 几点停 / 怎么停的」。**没有「采样循环异常退出」字样就说明是被外部杀掉或原生崩溃**（托管 finally 没机会跑）。
3. `网络监控.csv` 末几行 —— 看判定分布，先把「`无法探测`」和「真的正常」区分开。
4. 只有在需要判断「加速器认不认得出」时才跑 `-Action Detect`（15 秒以上，别催）。

**判断「卡在哪一跳」的口径**：网关和公网**同一轮一起坏** → 空口（本地无线）；**只有公网坏** → 路由器之后 / 出口；**隧道里测不到** → 标 `无法探测`，不算正常。

---

## 10. 提交前自检清单

- [ ] 语法解析 0 错
- [ ] `PSScriptAnalyzer` 恰好 11 条
- [ ] `.ps1` 带 BOM、CRLF；`.bat` 是 GBK
- [ ] 没有新增绝对路径 / 个人信息（用户名、机器名、私有目录）
- [ ] 后台监控已重启并跑通一次 `Status`
- [ ] `项目记录.md` 加了四段式条目；`CHANGELOG.md` 跟着更新
- [ ] 改的是**用户点名的那个项目**，没有顺手改同目录下别的项目

---

## 11. 打包与发版

两条硬规矩（都是踩过坑换来的）：

| 规矩 | 原因 |
|---|---|
| **zip 文件名一律 ASCII**：`net-quality-accelerator-monitor-v<版本>.zip` | 文件名带中文时，GitHub 在上传环节会把名字丢掉、回退成 `default.zip`，而且平台不支持给已上传的附件改名——只能删掉重传 |
| **解压后的顶层文件夹用中文名**：`网络质量与加速器监控` | 用户双击的是这个目录，中文名才认得出是什么；同时保证解压到桌面、下载目录都不会散成一堆文件 |

打包步骤（在仓库根目录执行）：

```powershell
$ver   = 'v12.8.1'
$inner = '网络质量与加速器监控'
$zip   = "dist\net-quality-accelerator-monitor-$ver.zip"
$stage = Join-Path $env:TEMP ([guid]::NewGuid().ToString('N'))
$root  = Join-Path $stage $inner
New-Item -ItemType Directory -Path $root -Force | Out-Null
foreach ($f in (git ls-files)) {
    $dst = Join-Path $root $f
    New-Item -ItemType Directory -Path (Split-Path $dst -Parent) -Force | Out-Null
    Copy-Item -LiteralPath $f -Destination $dst -Force
}
Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory($root, (Resolve-Path (Split-Path $zip -Parent)).Path + '\' + (Split-Path $zip -Leaf), 'Optimal', $true)
Remove-Item $stage -Recurse -Force
```

**`CreateFromDirectory` 的第一个参数必须是 `$root`（中文名那一层），并传 `includeBaseDirectory = $true`。** 如果传它的父目录 `$stage`，解压出来会多一层随机名目录。

打包后必查三样：

1. 顶层文件夹名 = `网络质量与加速器监控`，且**只有一个**
2. 条目数 = `git ls-files` 的数量
3. 记下 `Get-FileHash -Algorithm SHA256`，写进 Release 说明（**不要写进台账**，否则改文档→包变→改哈希→再改文档，循环）

发版时：**先确认附件在页面上显示的大小正确，再点 Publish**。附件上传失败会让 GitHub 草稿把标题和说明一起清空（草稿还在，内容没了）。说明事后可以单独编辑，不需要换版本重发。

## 12. 许可

MIT。改完愿意回馈就提 PR；不愿意也没关系，拿走随便用。

**作者**：冬月（Dongyue）—— 需求、设计取舍、逐项验收；DSH（DeepSeek Harness）—— 作者的 AI 开发助手（智能体），在作者指导下参与编码、测试与文档整理。
**免责声明**：见 [README.md](README.md) 的「免责声明」一节（只读不注入、数据只留本机、按 MIT 原样提供）。

#requires -Version 5.1
<#
  网络质量与加速器监控  v12.8
  Net Quality & Accelerator Monitor
  一键开关 · 连续记录网络质量 · 自动识别游戏加速器与 VPN · 分析报表

  作者：冬月 & DSH
        （DSH = DeepSeek Harness，是协助作者开发的 AI 智能体；界面里只写署名，不展开这层说明）
  许可：MIT（见同目录 LICENSE）
  说明：下文提到的「冬月」是本项目的作者与使用者，不是某个在线服务。

  ── 免责声明（全文见 README 的「免责声明」一节）──
  只读，不注入进程、不劫持流量、不修改游戏文件、不改 hosts / DNS、不装驱动。
  唯一的系统改动是可选的开机自启（写 HKCU 的 Run 项，再点一次即撤销）。
  数据只写在本机脚本所在目录；唯一的外发是节点归属地查询（对端 IP → ip-api.com）。
  与任何加速器厂商无关联；日志读不出来时显示「读不出 / 无法探测」，不猜一个好看的值。
  按 MIT 协议「原样提供」，使用本工具产生的后果由使用者自行承担。

  ── 它是干什么的 ──
  网络卡的时候，单次测速通常看不出问题 —— 卡是分时段的，几秒钟就过去了。
  这个脚本改成「连续记录」：每轮给「网关（宿舍 AP）」和「公网探测点」同一毫秒各发一个包，
  重复 20 次，把延迟 / 抖动 / 丢包连同「当时在用哪家加速器、哪个节点」一起写进 CSV。
  挂着跑几个小时后，就能回答「几点开始卡、卡在最后一跳还是学校出口」。

  ── 普通用法（推荐）──
  双击  网络质量与加速器监控.bat  ，全部操作走菜单：
     [1] 开始监控     后台运行，关掉窗口也不停
     [2] 停止监控     会顺手把当前报告存档
     [3] 查看状态     此刻连的是哪台 AP、走隧道还是直连、加速器认出了没有
     [4] 生成分析报告  按小时 / 按判定 / 按加速器统计，并附判定词说明
     [5] 设置探测目标  默认 223.5.5.5（阿里 DNS），可换成游戏服务器 IP
     [6] 探测加速器    看脚本认不认得出你正在用的加速器 / VPN
     [7] 查看历史报告  翻看每次停止时自动存的报告
     [8] 开机自启      关机重启后自动恢复采样（默认关）

  ── 命令行用法 ──
    powershell -File 网络质量与加速器监控.ps1 -Action Status     # 看此刻状态
    powershell -File 网络质量与加速器监控.ps1 -Action Report     # 生成分析报告
    powershell -File 网络质量与加速器监控.ps1 -Action Detect     # 探测加速器
    powershell -File 网络质量与加速器监控.ps1 -Action Start      # 后台开始采样
    powershell -File 网络质量与加速器监控.ps1 -Action Stop       # 停止并存档报告
    powershell -File 网络质量与加速器监控.ps1 -Action Ensure     # 巡检：没在跑就拉起（给计划任务用）

  ── 输出到哪 ──
    网络监控.csv      每轮一行的原始数据（首次运行自动建，旧文件按列名自动迁移）
    运行日志.txt      只记「几点起、几点停、怎么停的」，用来事后查是不是被强行终止
    历史报告\         每次停止时自动存的报告文本
    加速器适配\*.ini  每家加速器的日志读取规则；没有也能跑，只是少几列
    _路径缓存.txt     自动认出来的日志路径（本机缓存，不进版本库）

  ── 判定词表（报告里每个词的意思）──
    正常        公网丢包 0、抖动 ≤25ms、平均延迟 ≤80ms
    轻微抖动    抖动 25~60ms 且丢包 ≤5%
    空口尖峰    抖动 >60ms，且网关峰值与公网峰值落在同一时刻（卡在最后一跳，但没丢包）
    空口丢包    网关和公网在同一轮都丢包
    空口拥塞    公网延迟 >80ms 且丢包 ≥10%，同时网关也在变慢/丢包
    空口延迟高  公网延迟 >80ms，且网关跟着一起高
    出口抖动    抖动 >60ms，但网关没跟着卡（卡点在路由器之后）
    出口延迟高  平均延迟 >80ms，但不丢包
    出口丢包    公网丢包 ≥10%，但平均延迟 ≤80ms
    出口拥塞    公网平均延迟 >80ms 且丢包 ≥10%，网关正常
    无法探测    20 个包一个都没回来（对方不理 ICMP，或探测包在隧道里回不来）

  阈值说明：60 / 80 / 10 这几个数是经验线，不是物理定律。80ms 是人开始明显感觉到的门槛；
  网关用 60ms 是因为很多 AP 会对自己发出的 ICMP 限速，只抬抖动、不抬延迟和丢包 ——
  两个都超才认定「这一跳真堵」，否则会把 AP 的限速当成网络故障。

  ── 版本历史 ──
  见同目录 CHANGELOG.md（v2.0 至今逐条）。
  早期 v3 / v4 / v5 的详细设计说明也移到了那里，脚本头部只留「怎么用」。
#>

[CmdletBinding()]
param(
    [ValidateSet('Toggle', 'Start', 'Stop', 'Status', 'Report', 'Detect', 'History', 'Autostart', 'Ensure', 'Run')]
    [string]$Action = 'Toggle',

    # 留空则自动取默认网关
    [string]$Gateway = '',

    # 用来代表「公网」的探测点（要能响应 ICMP）。
    # 留空 = 先读脚本目录的「探测目标.txt」，没有就用 223.5.5.5
    [string]$WanIp = '',

    # 每轮探测之间的间隔秒数
    [int]$IntervalSec = 20,

    # 每轮打多少个包（网关和公网各打这么多）
    [int]$PacketCount = 20,

    # 包与包之间的间隔毫秒。1000 = 每轮铺满约 20 秒，和 ping 默认行为一致
    [int]$GapMs = 1000,

    # 单个包的超时毫秒
    [int]$TimeoutMs = 800,

    # 数据文件路径。留空 = 写在脚本所在目录；不往桌面扔文件。
    [string]$OutFile = ''
)

$ErrorActionPreference = 'SilentlyContinue'

# 数据文件默认写在脚本所在目录（不往桌面扔文件），可用 -OutFile 覆盖。
# 桌面路径在不同机器上不一样，写死它会降低可移植性。
if ([string]::IsNullOrWhiteSpace($OutFile)) {
    $scriptDir = if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) { $PSScriptRoot } else { (Get-Location).Path }
    $LogCsv    = Join-Path $scriptDir '网络监控.csv'
} else {
    $LogCsv = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutFile)
}
# PID 文件放在脚本目录，不放 %TEMP%。
# 临时目录会被系统或清理工具整体清空，一旦被清，连「进程还在不在」都无从判断，
# 事后也分不清是正常停止还是中途被终止 —— 这个教训是 11-25 那晚丢了一小时数据换来的。
$PidFile = Join-Path $PSScriptRoot '_monitor.pid'

# 运行日志：只记「几点启动、几点停、怎么停的」这类骨架事件，不记每轮采样。
# 万一哪天它自己没了，可以从这里查到最后一次是正常停止还是异常退出。
$RunLog = Join-Path $PSScriptRoot '运行日志.txt'

function Write-RunLog {
    param([string]$Message)
    try {
        $stamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
        [System.IO.File]::AppendAllText($RunLog, "$stamp  $Message`r`n", $Utf8NoBom)
    } catch {
        # 日志写不进去也不能影响监控本身（故意吞掉，绝不让它反过来打断监控）
        $null = $_
    }
}

$MyPath = $PSCommandPath
if ([string]::IsNullOrWhiteSpace($MyPath)) { $MyPath = $Invocation.MyCommand.Path }

# 开机自启只写 HKCU 下一个 Run 项：不碰计划任务、不需要管理员、删掉那一条就彻底失效。
$RunKeyPath   = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$RunValueName = 'CampusNetMonitor'

# ── 程序标识（状态页 / 报告 / 菜单统一用这几个常量，改版本只改这一处）──
$AppName    = '网络质量与加速器监控'
$AppVersion = 'v12.9'
$AppAuthor  = '冬月 & DSH'

$Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$Utf8Bom   = New-Object System.Text.UTF8Encoding($true)

# CSV 表头。顺序固定，迁移旧文件时按「列名」对应，不按位置。
# 第 21 列「探测路径」是每轮 Find-NetRoute 实测出来的（隧道 / 直连），
# 不是按「加速器是哪种模式」倒推 —— 路由模式常常只接管部分目的地，猜会写出假数据。
$CsvHeader = '时间,网关_平均ms,网关_抖动ms,网关_丢包,网关峰值ms,公网_平均ms,公网_抖动ms,公网_丢包,公网峰值ms,同步尖峰,判定,加速状态,加速游戏,加速节点,出口IP,节点推断,节点IP,节点归属,区服,节点进程,探测路径'

# 探测目标解析顺序：
#   1) 命令行 -WanIp
#   2) 脚本目录「探测目标.txt」（菜单 [5] 写的就是它）
#   3) 自动从候选里挑第一个能响应的公网 IP
# 第 3 条是为了「任意网络都能跑」：国外网络常常不通 223.5.5.5，
# 单一写死会让整份报告全是「无法探测」。
$TargetFile = Join-Path $PSScriptRoot '探测目标.txt'
$script:TargetIp   = ''
$script:TargetAuto = $false
$TargetCandidates = @('223.5.5.5', '114.114.114.114', '8.8.8.8', '1.1.1.1', '9.9.9.9')
if (-not [string]::IsNullOrWhiteSpace($WanIp)) {
    $script:TargetIp = $WanIp.Trim()
} elseif (Test-Path $TargetFile) {
    $v = Get-Content $TargetFile -TotalCount 1 -ErrorAction SilentlyContinue
    if (-not [string]::IsNullOrWhiteSpace($v)) { $script:TargetIp = ([string]$v).Trim() }
}

# ─────────────────────────────  工具函数  ─────────────────────────────

function Write-C {
    param([string]$Text, [string]$Color = 'Gray')
    Write-Host $Text -ForegroundColor $Color
}

# 安全转 int：空串、null、"  "、非数字一律当 0。
# 旧数据里可能有整列是空的情况（当初没测到网关），不能让它把统计搞崩。
function ToInt {
    param($Value)
    if ($null -eq $Value) { return 0 }
    $s = ([string]$Value).Trim()
    if ($s -eq '') { return 0 }
    $n = 0
    if ([int]::TryParse($s, [ref]$n)) { return $n }
    return 0
}

# 字符串在控制台里实际占几格：中日韩文字/全角符号算 2 格，其余算 1 格。
# 对齐的前提就是这个函数，不能直接用 $Text.Length。
function Get-DisplayWidth {
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return 0 }
    $w = 0
    foreach ($ch in $Text.ToCharArray()) {
        $c = [int]$ch
        $wide = ($c -ge 0x1100 -and $c -le 0x115F) -or
                ($c -ge 0x2E80 -and $c -le 0xA4CF) -or
                ($c -ge 0xAC00 -and $c -le 0xD7A3) -or
                ($c -ge 0xF900 -and $c -le 0xFAFF) -or
                ($c -ge 0xFE30 -and $c -le 0xFE6F) -or
                ($c -ge 0xFF01 -and $c -le 0xFF60) -or
                ($c -ge 0xFFE0 -and $c -le 0xFFE6)
        if ($wide) { $w += 2 } else { $w += 1 }
    }
    return $w
}

# 把一格内容补到指定显示宽度
function Format-Cell {
    param([string]$Text, [int]$Width, [string]$Align = 'Left')
    if ($null -eq $Text) { $Text = '' }
    $pad = $Width - (Get-DisplayWidth $Text)
    if ($pad -lt 0) { $pad = 0 }
    $filler = ' ' * $pad
    if ($Align -eq 'Right')  { return $filler + $Text }
    if ($Align -eq 'Center') {
        $left = [int][math]::Floor($pad / 2)
        return (' ' * $left) + $Text + (' ' * ($pad - $left))
    }
    return $Text + $filler
}

# 通用等宽表：先按内容算出每列显示宽度，再逐行拼。
# 只要字体是等宽/半角等宽，这张表在任何机器上都对得齐。
function Write-Table {
    param(
        [string[]]$Header,
        [string[]]$Align,
        [object[]]$Rows,
        [string[]]$RowColors = @(),
        [int]$Indent = 2
    )

    $n = $Header.Count
    if ($n -le 0) { return }

    $w = @()
    for ($i = 0; $i -lt $n; $i++) { $w += (Get-DisplayWidth $Header[$i]) }

    # 取一格：行是数组就按列号取；万一是对象，就按表头名字取。
    # 加这层兜底是因为早期踩过：给 Write-Table 传 pscustomobject 时，
    # $r[$i] 在单个对象上返回对象本身，整张表就渲染成 @{进程=...; 对端=...} 那种原始串。
    $cellOf = {
        param($row, $idx)
        if ($row -is [array]) { return [string]$row[$idx] }
        $p = $row.PSObject.Properties[$Header[$idx]]
        if ($null -ne $p) { return [string]$p.Value }
        return ''
    }

    foreach ($r in $Rows) {
        for ($i = 0; $i -lt $n; $i++) {
            $cw = Get-DisplayWidth (& $cellOf $r $i)
            if ($cw -gt $w[$i]) { $w[$i] = $cw }
        }
    }

    $lead = ' ' * $Indent

    $cells = @()
    for ($i = 0; $i -lt $n; $i++) { $cells += (Format-Cell -Text $Header[$i] -Width $w[$i] -Align $Align[$i]) }
    # TrimEnd：最后一列的补白是给对齐用的，别留在行尾（复制粘贴会带一堆空格）
    Write-Host (($lead + ($cells -join '  ')).TrimEnd()) -ForegroundColor Cyan

    $segs = @()
    for ($i = 0; $i -lt $n; $i++) { $segs += ('-' * $w[$i]) }
    Write-Host (($lead + ($segs -join '  ')).TrimEnd()) -ForegroundColor DarkGray

    for ($k = 0; $k -lt $Rows.Count; $k++) {
        $cells = @()
        for ($i = 0; $i -lt $n; $i++) { $cells += (Format-Cell -Text (& $cellOf $Rows[$k] $i) -Width $w[$i] -Align $Align[$i]) }
        $color = 'Gray'
        if ($RowColors.Count -gt $k -and -not [string]::IsNullOrWhiteSpace($RowColors[$k])) { $color = $RowColors[$k] }
        Write-Host (($lead + ($cells -join '  ')).TrimEnd()) -ForegroundColor $color
    }
}

function Resolve-Gateway {
    if (-not [string]::IsNullOrWhiteSpace($Gateway)) { return $Gateway }
    $route = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
             Where-Object { $_.NextHop -and $_.NextHop -ne '0.0.0.0' } |
             Sort-Object RouteMetric | Select-Object -First 1
    if ($route -and $route.NextHop) { return $route.NextHop }

    # 取不到默认网关就老实返回空。
    # 绝对不能 return 一个公网 DNS 冒充网关 —— 那会把「根本没测到网关」
    # 记成「网关状况良好」，整个判定逻辑跟着歪。
    return $null
}

# 自动识别「当前真正在承载默认路由」的那条链路，不写死网卡名字。
# 中文系统网卡别名是 WLAN、英文系统是 Wi-Fi、也有人改过名，
# 写死一个字符串在别人机器上必然失效。
function Get-ActiveLinkInfo {
    $none = [pscustomobject]@{ Alias = '—'; Name = '未连接'; LinkSpeed = '—'; Connected = $false }

    $route = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
             Where-Object { $_.NextHop -and $_.NextHop -ne '0.0.0.0' } |
             Sort-Object RouteMetric | Select-Object -First 1
    if (-not $route) { return $none }

    $idx     = $route.InterfaceIndex
    $adapter = Get-NetAdapter -InterfaceIndex $idx -ErrorAction SilentlyContinue
    if (-not $adapter) { return $none }

    $connProfile = Get-NetConnectionProfile -InterfaceIndex $idx -ErrorAction SilentlyContinue
    $name        = if ($connProfile) { $connProfile.Name } elseif ($adapter.Name) { $adapter.Name } else { '未连接' }
    $speed       = if ($adapter.LinkSpeed) { $adapter.LinkSpeed } else { '—' }
    $connected   = ($adapter.Status -eq 'Up')

    return [pscustomobject]@{
        Alias     = $adapter.InterfaceAlias
        Name      = $name
        LinkSpeed = $speed
        Connected = $connected
    }
}

# 从一串逐包时延算出统计量。-1 表示这个包没回来。
function Get-RttStat {
    param([int[]]$Series, [int]$Expected)

    $okTimes = @($Series | Where-Object { $_ -ge 0 })
    if ($okTimes.Count -eq 0) {
        return [pscustomobject]@{
            Avg = ''; Min = ''; Max = ''; Jitter = ''
            Loss = 100; PeakIndex = -1; Ok = 0
        }
    }

    $st = $okTimes | Measure-Object -Average -Minimum -Maximum

    # 峰值出现在第几个包里 —— 用来判断两侧是不是「同一时刻」卡的
    $peakIndex = -1
    for ($i = 0; $i -lt $Series.Count; $i++) {
        if ($Series[$i] -ge 0 -and $Series[$i] -eq [int]$st.Maximum) { $peakIndex = $i; break }
    }

    $loss = 0
    if ($Expected -gt 0) { $loss = [int][math]::Round((($Expected - $okTimes.Count) * 100.0) / $Expected) }

    return [pscustomobject]@{
        Avg       = [int][math]::Round($st.Average)
        Min       = [int]$st.Minimum
        Max       = [int]$st.Maximum
        Jitter    = [int]([int]$st.Maximum - [int]$st.Minimum)
        Loss      = $loss
        PeakIndex = $peakIndex
        Ok        = $okTimes.Count
    }
}

# 网关和公网「同一时刻各发一个包」，重复 PacketCount 次。
# 这是 v3 的核心：两个包在同一毫秒出去，一次瞬时卡顿会同时打中两个目标，
# 于是能分清卡点在 WiFi 那一跳（两侧同时慢）还是在路由器之后（只有公网慢）。
function Measure-Pair {
    param(
        [string]$Gateway,
        [string]$WanIp,
        [int]$Count     = 20,
        [int]$GapMs     = 1000,
        [int]$TimeoutMs = 800
    )

    $hasGw = -not [string]::IsNullOrWhiteSpace($Gateway)

    $wanSeries = @()
    $gwSeries  = @()
    for ($i = 0; $i -lt $Count; $i++) { $wanSeries += -1; $gwSeries += -1 }

    $pWan = New-Object System.Net.NetworkInformation.Ping
    $pGw  = $null
    if ($hasGw) { $pGw = New-Object System.Net.NetworkInformation.Ping }

    try {
        for ($i = 0; $i -lt $Count; $i++) {
            # 网络刚起来 / 刚断开时，.NET 的 Ping 会抛「Ping 请求期间发生异常」，
            # 而且这个 Ping 对象之后可能一直坏着（实测 2026-11-28 23:19 重启后自启就是这么死的）。
            # 抛了就换一个新的再继续，这一包按丢失算，绝不让它把整个后台进程带走。
            try {
                $tWan = $pWan.SendPingAsync($WanIp, $TimeoutMs)
                $tGw  = $null
                if ($pGw) { $tGw = $pGw.SendPingAsync($Gateway, $TimeoutMs) }

                if ($tGw) {
                    [void][System.Threading.Tasks.Task]::WaitAll(@($tWan, $tGw))
                } else {
                    [void]$tWan.Wait()
                }
            }
            catch {
                try { $pWan.Dispose() } catch { $null = $_ }
                $pWan = New-Object System.Net.NetworkInformation.Ping
                if ($pGw) {
                    try { $pGw.Dispose() } catch { $null = $_ }
                    $pGw = New-Object System.Net.NetworkInformation.Ping
                }
                if ($i -lt ($Count - 1) -and $GapMs -gt 0) { Start-Sleep -Milliseconds $GapMs }
                continue
            }

            if ($tWan.Status -eq 'RanToCompletion' -and $tWan.Result -and
                $tWan.Result.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) {
                $wanSeries[$i] = [int]$tWan.Result.RoundtripTime
            }

            if ($tGw -and $tGw.Status -eq 'RanToCompletion' -and $tGw.Result -and
                $tGw.Result.Status -eq [System.Net.NetworkInformation.IPStatus]::Success) {
                $gwSeries[$i] = [int]$tGw.Result.RoundtripTime
            }

            if ($i -lt ($Count - 1) -and $GapMs -gt 0) { Start-Sleep -Milliseconds $GapMs }
        }
    }
    finally {
        $pWan.Dispose()
        if ($pGw) { $pGw.Dispose() }
    }

    $wanStats = Get-RttStat -Series $wanSeries -Expected $Count
    $gwStats  = Get-RttStat -Series $gwSeries  -Expected $Count

    # 「同步尖峰」：两侧的最大延迟都≥100ms，且落在相邻的包里。
    # 说明这一次卡顿把两个目标的一对包同时堵住了 → 卡点在共同的那段链路上。
    $correlated = $false
    if ($hasGw -and $wanStats.PeakIndex -ge 0 -and $gwStats.PeakIndex -ge 0) {
        $delta = [int][math]::Abs($wanStats.PeakIndex - $gwStats.PeakIndex)
        if ($delta -le 1 -and [int]$wanStats.Max -ge 100 -and [int]$gwStats.Max -ge 100) {
            $correlated = $true
        }
    }

    return [pscustomobject]@{
        HasGateway = $hasGw
        Wan        = $wanStats
        Gw         = $gwStats
        Correlated = $correlated
    }
}

# 判定。用词见文件头的词表；Show-Report 按这些字符串做分类统计，
# 改词必须同时改 Show-Report 里的归类，否则统计会漏。
function Get-Verdict {
    param($Wan, $Gw, [bool]$HasGateway, [bool]$Correlated)

    if ($null -eq $Wan -or $Wan.Avg -eq '' -or [int]$Wan.Loss -ge 100) { return '无法探测' }
    # 一个包都没回来时，写入侧存的是 0/0/0（不是 100% 丢包）。
    # 真实链路不可能「平均 0ms 且抖动 0ms」，那说明这一轮根本没有数据，
    # 不能因为它看起来「又快又不丢包」就当成正常 —— 那是把「不知道」美化成了「很好」。
    $wAvg = 0; $wJit = 0; $wLoss = 0
    if ($Wan.Avg    -ne '') { $wAvg  = [int]$Wan.Avg }
    if ($Wan.Jitter -ne '') { $wJit  = [int]$Wan.Jitter }
    if ($Wan.Loss   -ne '') { $wLoss = [int]$Wan.Loss }
    if ($wAvg -le 0 -and $wJit -le 0 -and $wLoss -le 0) { return '无法探测' }

    $avg      = [int]$Wan.Avg
    $jitter   = [int]$Wan.Jitter
    $loss     = [int]$Wan.Loss
    $gwLoss   = 0
    $gwAvg    = 0
    $gwBad    = $false
    if ($HasGateway -and $null -ne $Gw) {
        if ($Gw.Loss -ne '') { $gwLoss = [int]$Gw.Loss }
        if ($Gw.Avg  -ne '') { $gwAvg  = [int]$Gw.Avg }
        # 网关自己也坏 → 卡在最后一跳（宿舍 AP），不是出口。
        # 阈值 60ms / 10%：AP 偶尔会对自己的 ICMP 限速，但那只抬抖动，
        # 不会同时把延迟和丢包一起拉上去；两个都中就是真堵在最后一跳。
        $gwBad = ($gwAvg -ge 60) -or ($gwLoss -ge 10)
    }

    # 这两行原来不看网关，导致「两侧一起崩」被算成出口拥塞 ——
    # 2026-11-26 17:16:21 那轮（公网 107ms、网关 97ms、两边都丢 55%）就是这么误标的。
    if ($avg -gt 80 -and $loss -ge 10) {
        if ($gwBad) { return '空口拥塞' }
        return '出口拥塞'
    }
    if ($avg -gt 80) {
        if ($gwBad) { return '空口延迟高' }
        return '出口延迟高'
    }

    # 抖动大：先判断是不是空口（两侧同一时刻被打断），再退回出口。
    # 顺序很重要 —— 「空口丢包」必须排在「丢包≥10% 就算出口丢包」前面，
    # 否则两侧一起丢包会被误判成出口的问题。
    if ($jitter -gt 60) {
        if ($HasGateway -and $gwLoss -gt 0 -and $loss -gt 0) { return '空口丢包' }
        if ($HasGateway -and $Correlated)                    { return '空口尖峰' }
        if ($loss -ge 10)                                    { return '出口拥塞' }
        return '出口抖动'
    }

    if ($loss -ge 10) {
        if ($gwBad) { return '空口丢包' }
        return '出口丢包'
    }
    # 5%（20 包丢 1 个）算正常 —— 这是 WiFi 上的常态噪声，不是「抖动」也不是「拥塞」。
    # 2026-11-27 实测：146 轮里有 78 轮只是丢了 1 个包、抖动才 4-5ms，
    # 却被算成「轻微抖动」，把正常率从 90% 压到 42%，跟体感完全不符。
    if ($jitter -le 25 -and $loss -le 5) { return '正常' }

    return '轻微抖动'
}

# ─────────────────  加速器状态识别：通用信号为主，日志适配为增强  ─────────────────
#
# 设计目标：不管谁下载、放在哪台电脑、用哪种加速器、什么网络环境，都能给出状态。
#
# 第一层（通用，必需，零配置）：只看 Windows 自己暴露的「网卡 / 路由 / 代理」。
#   所有做流量接管的网游加速器和 VPN，实现方式就那么几种：一张虚拟网卡 + 改路由，
#   或者虚拟网卡 + WFP 驱动按进程过滤。所以下面这些信号是跨厂商共通的：
#     · 接口类型是「隧道(131) / PPP(23) / 厂商虚拟(53)」 —— 这是 Windows 自己的分类，比名字可靠
#     · Up 状态网卡上挂着 /30 或 /32 的点对点地址 —— 隧道网卡的典型长相
#     · 名字或描述里出现 VPN / TUN / TAP / WireGuard / Clash 之类
#     · 一张网卡上挂着上百条明细路由（按目标分流）
#     · 默认路由被改指向上面这些网卡
#   命中任一条就说明「流量被第三方接管了」。
#
# 第二层（增强，可选）：读厂商日志，拿到「游戏名 / 节点 / 出口 IP」——
#   这三样只有加速器界面和自己的日志里才有，网卡上永远看不出来。
#   规则写在 加速器适配\*.ini，一个厂商一个文件。认不出来就当没有，不影响第一层。
#
# 第三层（兜底）：两层都拿不到时写「不确定」，不写「未加速」。
#   把「在加速但没认出来」记成「没加速」，会让报告里的「加速 vs 直连」对比彻底失真，
#   那比承认不知道更糟。

function Resolve-Target {
    <#  探测目标还没定（既没给 -WanIp，也没有 探测目标.txt）时，自动挑一个能响的公网 IP。
        这是「任意网络都能跑」的关键：国外网络常常不通 223.5.5.5。 #>
    if (-not [string]::IsNullOrWhiteSpace($script:TargetIp)) { return $script:TargetIp }
    foreach ($c in $TargetCandidates) {
        $ok = $false
        try {
            $ping   = New-Object System.Net.NetworkInformation.Ping
            $reply  = $ping.Send($c, 800)
            if ($reply -and ([string]$reply.Status -eq 'Success')) { $ok = $true }
        } catch { $ok = $false }
        if ($ok) {
            $script:TargetIp   = $c
            $script:TargetAuto = $true
            if ($c -eq $TargetCandidates[0]) {
                Write-RunLog ('探测目标：{0}（默认候选，能通）' -f $c)
            } else {
                Write-RunLog ('探测目标自动选定：{0}（前面的候选不通，已后移）' -f $c)
            }
            return $c
        }
    }
    $script:TargetIp   = $TargetCandidates[0]
    $script:TargetAuto = $true
    Write-RunLog ('探测目标候选全部不通，退回 {0}' -f $script:TargetIp)
    return $script:TargetIp
}

$ScriptBase = if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) { $PSScriptRoot } else { (Get-Location).Path }
$AccelAdapterDir = Join-Path $ScriptBase '加速器适配'

# 名字或描述里出现这些词，就当成「像隧道」的证据
$VpnNameHints = 'vpn|tunnel|\btun\b|\btap\b|wireguard|openvpn|pptp|l2tp|sstp|softether|zerotier|tailscale|netbird|clash|v2ray|xray|sing-box|shadowsocks|proxy|加速|网游'

# 这些是本机虚拟化（Hyper-V / WSL / VirtualBox / Docker）的网卡，不是加速器。
# 不排除它们，很多人机器上会天天误报「加速中」。
$VirtExcludeHints = 'hyper-v|vethernet|virtualbox|vmware|docker|wsl|loopback|npcap|teredo|isatap|bluetooth|蓝牙|mihomo'

# 「疑似加速器进程」的路径关键词。只用于提示，不参与判定。
# 弱证据：单独一条不足以认定，凑够两条才认定。
# 之所以要「两条」而不是一条：窗口标题太好仿造 —— 浏览器开一个叫「XX加速器」的网页，
# 标题就命中了；作者本人的开发助手（DSH）自己的会话标题也含「加速」二字，v10.9 误报过一次。
# 但「标题写着加速器」+「安装目录里躺着 xxx_booster.exe」两条同时成立，就基本没得跑。
$AccelPathTokens  = '(?i)(jsq|jiasu|jiasuqi|accel|accelerat|booster|speedup|speed ?up|vpn|qihang)'
$AccelSiblingExes = '(?i)(booster|accel|jiasu|speedup|vpn)'
$AccelTitleDeny   = '(?i)^(msedge|chrome|firefox|iexplore|opera|brave|vivaldi|360se|360chrome|qqbrowser|sogouexplorer|thunderbird|devenv|code|notepad|explorer|wechat|qq|cloudmusic|steamwebhelper)$'
$AccelProcHints = '加速|网游|accelerator|gameboost|game booster|vpn|tunnel|proxy|clash|v2ray|wireguard|openvpn|leigod|雷神|奇游|qiyou|biubiu|etalien|alien|bmoptimizer|networkdaemon|guguai|古怪|xunyou|迅游|uu_|uu\.exe|netease|网易|heybox|小黑盒|xlacc|迅雷|glacc|给梨|ybb|游帮帮|xianniu|鲜牛|akplatform|ttvoice|ccspeed|ccjs|tmplatform|xaoyao'

# ── 「疑似 VPN 进程」专用名单（v11.2）──
# 冬月要求：识别范围不能只限游戏加速器。游戏加速器名单（$AccelProcHints）里虽然也带 vpn/clash/v2ray 这几个词，
# 但那只是为了「别漏」；真按厂商区分，VPN 用的是另一批东西：Wintun 隧道、socks 入站、订阅链接，
# 而且很多 VPN 客户端名字里一个「加速」都没有（Tailscale / WireGuard / FortiClient），不进这份名单就永远看不见。
$VpnProcHints = '(?i)(openvpn|wireguard|wg\.exe|wintun|tap-windows|softether|tailscale|zerotier|netbird|cloudflare.?warp|warp-svc|1\.1\.1\.1|clash|mihomo|v2ray|xray|sing-box|nekoray|hiddify|qv2ray|shadowsocks|ss-local|trojan|anyconnect|openconnect|forticlient|globalprotect|forti?vpn|nordvpn|expressvpn|surfshark|protonvpn|windscribe|astrill|purevpn|ipvanish|hide\.me|tunnelbear|hotspot.?shield|ivacy|mullvad|letsvpn|astrillvpn|psiphon|latern|\bvpn\w*)'
# VPN 的路径词（比加速器那套多几个技术型关键词）
$VpnPathTokens = '(?i)(openvpn|wireguard|wintun|softether|tailscale|zerotier|clash|mihomo|v2ray|xray|sing-?box|nekoray|hiddify|shadowsocks|trojan|anyconnect|openconnect|forticlient|globalprotect|vpn)'
# 只出现在 VPN / 代理类产品里的词。用来把「VPN 隧道」和「游戏加速器隧道」分开（v11.3）：
# 两者都建网卡、都改路由，但结论里说成「加速中」会让冬月以为有游戏加速器在给他提速。
$VpnTunnelHints = '(?i)(zerotier|tailscale|wireguard|openvpn|softether|netbird|clash|mihomo|v2ray|xray|sing-?box|shadowsocks|trojan|anyconnect|openconnect|forticlient|globalprotect|pptp|l2tp|sstp|warp)'
# 「加速器 + VPN」合起来的路径词：模块路径归属判据要用（E5）
$AccelOrVpnPathTokens = '(?i)(jsq|jiasu|jiasuqi|accel|accelerat|booster|speedup|speed ?up|vpn|qihang|openvpn|wireguard|wintun|softether|tailscale|zerotier|clash|mihomo|v2ray|xray|sing-?box|nekoray|hiddify|shadowsocks|trojan|anyconnect|openconnect|forticlient|globalprotect)'

# ── 「疑似加速器进程」的多信号取证（v10.9）──
# 光靠名字认不出没登记过的厂商（冬月 2026-11-29 问的就是这个），所以再加几组
# 跟厂牌无关的证据。下面这份是「公共零件」的模块名（全小写），不是厂商名：
# 跑加速要么改路由、要么挂 WFP 过滤、要么做本地 socks/LSP 重定向，
# 每一路都要用某个通用 SDK，新厂商换壳多半还在用同一批零件。
$AccelEngineFiles = @(
    'nfapi.dll'                 # NetFilter SDK
    'libsocks.dll'              # SocksSDK
    'libsocksmode4.dll'
    'socksengine.exe'
    'redirector.dll'            # 进程流量重定向
    'opennetfilter.dll'         # jsqsdk（AK / TT语音 / TM 共用）
    'wintunsocksdll.dll'
    'wintun.dll'                # Wintun 隧道
    'mode4.dll'
    'lspmode.dll'
    'lspmode64.dll'
    'networkdlllsp64.dll'       # LSP 注入
    'sdknetfilter.dll'
)

# 主窗口标题里出现这些词也算一条证据（「网易UU加速器」「外星仔加速器」这类）。
$AccelTitleHints = '加速器|网游加速|游戏加速|VPN|Game ?Booster'
# 明确「不做日志适配器」的加速器：本机没有任何能读的状态源，把原因写在这里，
# 免得以后每隔一阵又去翻一遍日志。这里只登记事实，不参与任何判定。
$AccelNoAdapter = @(
    [pscustomobject]@{
        name    = '外星仔'
        process = 'etalien'
        reason  = '它自己的日志里只有一句 init!，不建网卡、不改路由、不加只在加速时才有的临时进程'
        reason2 = '驱动 wxrjsqxyz 常驻不卸载，重定向贴在游戏进程自己身上（Redirector.dll），加速与不加速时本机看起来一模一样'
        limit   = '所以只能判「客户端在跑」，判不出「此刻在不在加速」'
    }
)

# ────────────────  每轮快照（v12.1）：一轮只取一次进程 / 驱动 / 连接表  ────────────────
#
# 为什么要有这一层：
#   一轮采样里 Get-AccelProcess 会被调 5 次（自己、WFP 判据、连接兜底、在场名单、疑似进程表），
#   每次都要重新取一遍进程表 + 父进程表 + 整张 TCP 连接表；Get-RelayPeer 还要按 pid 逐个查连接。
#   实测这些重复查询能占掉一轮里几百毫秒的纯开销，而它们的结果在同一秒内几乎不变。
#   所以改成「一轮开头取一份，其余地方读缓存」。
#
# 为什么敢缓存：
#   缓存有寿命（$SnapTtlSec 秒），过期自动重取；采样一轮里的查询都集中在同一秒内，
#   而加速器状态的变化尺度是分钟级 —— 十几秒前的进程表不会影响判定。
$script:SnapProcs   = $null
$script:SnapDrivers = $null
$script:SnapTcp     = $null
$script:SnapParents = $null
$script:SnapPaths   = $null
$script:SnapAt      = [datetime]::MinValue
$script:SnapTtlSec  = 15
$script:ModScanCache = @{}   # pid → 本轮已扫过的模块结论（每轮清空）

function Initialize-RoundSnapshot {
    <#  立刻重取一份快照。一轮采样开头调一次；Detect / Status 这类一次性命令也会在第一次取数时自动调。 #>
    $script:SnapAt      = Get-Date
    $script:ModScanCache = @{}
    $script:SnapProcs   = @(Get-Process -ErrorAction SilentlyContinue)
    try { $script:SnapDrivers = @(Get-CimInstance Win32_SystemDriver -ErrorAction SilentlyContinue) } catch { $script:SnapDrivers = @() }
    try { $script:SnapTcp = @(Get-NetTCPConnection -ErrorAction SilentlyContinue) } catch { $script:SnapTcp = @() }
    $pp = @{}
    $paths = @{}
    # 一次 CIM 同时取父进程和可执行路径：实测 122 毫秒、覆盖 93% 的进程，
    # 而逐个进程读 .Path 要 6.5 毫秒 × 250 个进程 ≈ 1.6 秒，而且在 Get-AccelProcess 里被读了 3 遍。
    try {
        foreach ($ci in @(Get-CimInstance -ClassName Win32_Process -Property ProcessId, ParentProcessId, ExecutablePath -ErrorAction SilentlyContinue)) {
            $pp[[int]$ci.ProcessId] = [int]$ci.ParentProcessId
            if ($ci.ExecutablePath) { $paths[[int]$ci.ProcessId] = [string]$ci.ExecutablePath }
        }
    } catch { $pp = @{}; $paths = @{} }
    $script:SnapParents = $pp
    $script:SnapPaths = $paths
}

function Test-SnapshotExpired {
    if ($null -eq $script:SnapProcs) { return $true }
    return (((Get-Date) - $script:SnapAt).TotalSeconds -gt $script:SnapTtlSec)
}

function Get-SnapProcessList   { if (Test-SnapshotExpired) { Initialize-RoundSnapshot }; return $script:SnapProcs }
function Get-SnapDriverList { if (Test-SnapshotExpired) { Initialize-RoundSnapshot }; return $script:SnapDrivers }
function Get-SnapTcp     { if (Test-SnapshotExpired) { Initialize-RoundSnapshot }; return $script:SnapTcp }
function Get-SnapParentMap { if (Test-SnapshotExpired) { Initialize-RoundSnapshot }; return $script:SnapParents }
function Get-SnapPathMap   { if (Test-SnapshotExpired) { Initialize-RoundSnapshot }; return $script:SnapPaths }

function Get-ProcPath {
    <#  取进程的可执行路径：先查本轮快照（CIM 一次取回），查不到才回退到逐个读 .Path。
        回退只发生在系统进程（Idle / System / csrss / services …）身上，它们不可能是加速器。 #>
    param($Proc)
    if ($null -eq $Proc) { return '' }
    $id = 0
    try { $id = [int]$Proc.Id } catch { $id = 0 }
    if ($id -gt 0) {
        try {
            $map = Get-SnapPathMap
            if ($map -and $map.ContainsKey($id) -and $map[$id]) { return [string]$map[$id] }
        } catch { $null = $_ }
    }
    try { return [string]$Proc.Path } catch { return '' }
}
function Get-VpnSignal {
    <#  只看本机有没有「流量被第三方接管」的通用证据。
        不判断是哪家、不判断节点，只判断有没有被接管、以及证据有多硬。 #>
    $evidences = New-Object System.Collections.ArrayList
    $hits      = New-Object System.Collections.ArrayList
    $strong    = $false
    $weak      = $false
    $vpnTun    = $false

    foreach ($a in @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })) {
        $why = @()

        # (1) 前缀长度 >= 30：点对点隧道的典型特征（古怪实测 10.4.3.2/32）
        $ip4 = @(Get-NetIPAddress -InterfaceIndex $a.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                 Where-Object { $_.IPAddress -notlike '169.254.*' -and $_.IPAddress -ne '127.0.0.1' })
        $prefix = 0
        if ($ip4.Count -gt 0) { $prefix = [int]$ip4[0].PrefixLength }
        if ($prefix -ge 30) { $why += ('点对点地址 /{0}' -f $prefix) }

        # (2) 接口类型：131=隧道 23=PPP 53=厂商虚拟
        $ityp = 0
        if ($null -ne $a.InterfaceType) { $ityp = [int]$a.InterfaceType }
        if (@(131, 23, 53) -contains $ityp) { $why += ('接口类型 {0}' -f $ityp) }

        # (3) 名字或描述命中隧道关键词
        $nameHit = (($a.Name -match $VpnNameHints) -or ($a.InterfaceDescription -match $VpnNameHints))
        if ($nameHit) { $why += '名称像隧道' }

        # (4) 分流膨胀：一张网卡挂上百条明细路由，说明有东西在按目标分流
        $rc = @(Get-NetRoute -InterfaceIndex $a.ifIndex -ErrorAction SilentlyContinue).Count
        if ($rc -ge 100) { $why += ('路由 {0} 条' -f $rc) }
        # 2026-11-29 实测：ZeroTier 加入网络但还没被授权时，网卡已经 Up、名字也像隧道，
        # 却只有 169.254 链路本地地址、根本没承载流量 —— 旧逻辑凭名字就给 strong，报出「加速中·路由模式」。
        # 所以「名字」单独一条不算强证据，必须有真实地址或别的硬特征。
        $hasRealIp = ($ip4.Count -gt 0)
        $hardHit   = ($prefix -ge 30) -or (@(131, 23, 53) -contains $ityp) -or ($rc -ge 100)
        $isVpnNic  = (($a.Name -match $VpnTunnelHints) -or ($a.InterfaceDescription -match $VpnTunnelHints))

        if ($why.Count -gt 0) {
            # 名字像隧道、但网卡上没有任何真实 IPv4（只有 169.254）= 隧道建好了却没连上/没被授权
            $thisStrong = ($hardHit -or $hasRealIp)
            [void]$hits.Add([pscustomobject]@{
                Name = $a.Name; Desc = $a.InterfaceDescription; ifIndex = [int]$a.ifIndex
                Type = $ityp; Prefix = $prefix; Routes = $rc; Why = ($why -join '、')
                Strong = $thisStrong; Vpn = $isVpnNic
            })
            if ($thisStrong) {
                [void]$evidences.Add(('网卡「{0}」：{1}' -f $a.Name, ($why -join '、')))
                $strong = $true
                if ($isVpnNic) { $vpnTun = $true }
            } else {
                [void]$evidences.Add(('网卡「{0}」：{1} —— 但这张网卡没有可用地址（只有 169.254 链路本地），可能没连上或没被授权，不算在承载流量' -f $a.Name, ($why -join '、')))
                $weak = $true
            }
        } elseif (($a.Virtual -eq $true) -and -not ($a.InterfaceDescription -match $VirtExcludeHints)) {
            [void]$hits.Add([pscustomobject]@{
                Name = $a.Name; Desc = $a.InterfaceDescription; ifIndex = [int]$a.ifIndex
                Type = $ityp; Prefix = $prefix; Routes = $rc; Why = '虚拟网卡（证据弱）'
            })
            [void]$evidences.Add(('网卡「{0}」是虚拟网卡，但名字不像隧道' -f $a.Name))
            $weak = $true
        }
    }

    # (5) 默认路由是不是被改到了上面这些网卡上
    $defaultOnTunnel = $false
    # 可能有两条默认路由（加速器会给隧道也加一条，但度量极大、根本不生效），
    # 所以必须按「总度量 = RouteMetric + InterfaceMetric」排序取最小的那条，否则会误判。
    $defRows = @(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
                 Where-Object { $_.NextHop -ne '0.0.0.0' } |
                 Sort-Object { [int]$_.RouteMetric + [int]$_.InterfaceMetric })
    if ($defRows.Count -gt 0) {
        $defIdx  = [int]$defRows[0].ifIndex
        $defName = [string]$defRows[0].InterfaceAlias
        if (@($hits | Where-Object { $_.ifIndex -eq $defIdx }).Count -gt 0) {
            $defaultOnTunnel = $true
            [void]$evidences.Add(('默认路由指向「{0}」（总度量 {1}），不是物理网卡' -f $defName, ([int]$defRows[0].RouteMetric + [int]$defRows[0].InterfaceMetric)))
            $strong = $true
        }
    }

    # (6) 系统代理：有些代理/加速器走系统代理接管
    $proxyOn = $false
    $ie = Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Internet Settings' -ErrorAction SilentlyContinue
    if ($ie -and $null -ne $ie.ProxyEnable -and [int]$ie.ProxyEnable -eq 1) {
        $proxyOn = $true
        $psText = [string]$ie.ProxyServer
        if ([string]::IsNullOrWhiteSpace($psText)) { $psText = '地址未填' }
        [void]$evidences.Add(('系统代理已开启：{0}' -f $psText))
        $weak = $true
    }

    # (7) 反代型：hosts 把域名指到本机 + 本机端口反代。
    #     这类工具（Steam++ / Watt Toolkit / hosts 编辑器一类）完全不碰路由和网卡，
    #     上面五条必然全部落空，只能从这里看。
    $hostsPath  = Join-Path $env:WINDIR 'System32\drivers\etc\hosts'
    $hostsCount = 0
    if (Test-Path $hostsPath) {
        $hostsCount = @(Get-Content $hostsPath -ErrorAction SilentlyContinue |
                        Where-Object { $_ -match '^\s*(127\.0\.0\.1|::1)\s+\S' }).Count
    }
    $edgeText     = ''
    $reverseProxy = $false
    if ($hostsCount -ge 1) {
        foreach ($port in @(443, 80)) {
            foreach ($conn in @(Get-NetTCPConnection -State Listen -LocalPort $port -ErrorAction SilentlyContinue)) {
                $pr = Get-Process -Id $conn.OwningProcess -ErrorAction SilentlyContinue
                if ($null -eq $pr) { continue }
                $sigText = ([string]$pr.ProcessName + ' ' + (Get-ProcPath $pr))
                if ($sigText -match $AccelProcHints) {
                    $edgeText = ('本地 {0} 端口反代（{1}）' -f $port, $pr.ProcessName)
                    $reverseProxy = $true
                    break
                }
            }
            if ($reverseProxy) { break }
        }
    }
    if ($reverseProxy) {
        [void]$evidences.Add(('{0}；hosts 指向本机的域名 {1} 条' -f $edgeText, $hostsCount))
    } elseif ($hostsCount -ge 3) {
        [void]$evidences.Add(('hosts 里有 {0} 条域名指向本机，但没有进程在反代 —— 可能加速器退出了没把 hosts 还原' -f $hostsCount))
        $weak = $true
    }

    $level = 'none'
    if ($strong) { $level = 'strong' } elseif ($weak) { $level = 'weak' }

    return [pscustomobject]@{
        Level            = $level
        Active           = ($level -eq 'strong')
        Adapters         = @($hits)
        ProxyOn          = $proxyOn
        DefaultOnTunnel  = $defaultOnTunnel
        HostsCount       = $hostsCount
        ReverseProxy     = $reverseProxy
        VpnTunnel        = $vpnTun
        EdgeText         = $edgeText
        Evidence         = @($evidences)
    }
}

function Get-AccelProcess {
    <#  找「看起来像加速器 / VPN」的进程。只用于给提示，不参与判定。

        以前只认 $AccelProcHints 里的名字：名单里没登记的厂商，本机完全看不见。
        现在按四条互相独立的证据判断；认定条件＝名称 / 引擎 / 本地代理中转 任一成立（标题只算旁证），依据全部打在输出里：

          ① 名称：路径或目录命中 $AccelProcHints（原来的做法，现在只算一条证据）。
          ② 标题：主窗口标题里有「加速器 / VPN」这类词。**只看不算数**：任何软件都可能在标题里写「加速」，它只给别的证据加一条旁证。
          ③ 引擎：这个进程自己加载了 NetFilter / SocksSDK / jsqsdk / Wintun / LSP / 重定向 这些公共组件（看模块表，不看目录）。
          ④ 代理：自己在回环上监听，且有别的进程真连进来（本地代理中转的行为特征）。
             这一条不能单独当结论 —— 迅雷、Steam 也这么干，所以还要求同时有
             ≥3 条境外已建立连接。

        仍然有看不见的情况：既不写日志、不建网卡、不改路由、不加临时进程、
        又不用任何公共 SDK 的（外星仔那种），本机层面就是无痕，只能判「客户端在跑」。
    #>
    $res = New-Object System.Collections.ArrayList


    # ── 进程表按 pid 建索引（v11.2）：父子链判据要用，顺便避免主循环里重复 Get-Process ──
    $allProcs = @(Get-SnapProcessList)
    $procById = @{}
    foreach ($q in $allProcs) { $procById[[int]$q.Id] = $q }
    # 父进程表：PS 5.1 的 Get-Process 返回的是 .NET Framework 的 Process，没有 .Parent 属性，
    # 只能走一次 CIM 把 ProcessId→ParentProcessId 全取下来（约 0.2 秒，一轮只取一次）。
    $parentOf = Get-SnapParentMap
    # 「便宜版」的疑似判定：只看名字 / 路径，不碰模块表 —— 父进程链最多往上爬 3 层，
    # 每层都去遍历模块表会把 Detect 从 15 秒拖到分钟级。
    $cheapAccel = @{}
    foreach ($q in $allProcs) {
        $qp = ''
        $qp = Get-ProcPath $q
        if ([string]::IsNullOrWhiteSpace($qp)) { continue }
        if (($qp -match $AccelProcHints) -or ($qp -match $VpnProcHints) -or ($qp -match $AccelPathTokens)) { $cheapAccel[[int]$q.Id] = $true }
    }
    # ── 网络一次性取全，按 pid 复用，避免每个进程各查一遍 ──
    $conns = @(Get-SnapTcp)
    $loop4 = '127.0.0.1'
    $loop6 = '::1'
    $privPtn = '^(10\.|127\.|169\.254\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.|0\.0\.0\.0$|::|fe80|fc|fd)'
    $listenPort = @{}
    $listenPids = @{}
    $foreignCnt = @{}
    $intoCnt    = @{}
    # 第一趟：谁在回环上监听
    foreach ($c in $conns) {
        if ([string]$c.State -ne 'Listen') { continue }
        $pid0 = 0
        try { $pid0 = [int]$c.OwningProcess } catch { $pid0 = 0 }
        $lp = 0
        try { $lp = [int]$c.LocalPort } catch { $lp = 0 }
        if ($pid0 -le 0 -or $lp -le 0) { continue }
        $la = [string]$c.LocalAddress
        if ($la -eq $loop4 -or $la -eq '0.0.0.0' -or $la -eq '::' -or $la -eq $loop6) {
            $listenPort[[string]$lp] = $pid0
            $listenPids[$pid0] = $true
        }
    }
    # 第二趟：连进来的 / 连出去的
    foreach ($c in $conns) {
        if ([string]$c.State -ne 'Established') { continue }
        $pid0 = 0
        try { $pid0 = [int]$c.OwningProcess } catch { $pid0 = 0 }
        if ($pid0 -le 0) { continue }
        $ra = [string]$c.RemoteAddress
        if ($ra -eq $loop4 -or $ra -eq $loop6) {
            $rp = 0
            try { $rp = [int]$c.RemotePort } catch { $rp = 0 }
            if ($rp -le 0) { continue }
            $key = [string]$rp
            if (-not $listenPort.ContainsKey($key)) { continue }
            $owner = [int]$listenPort[$key]
            if ($owner -ne $pid0) {
                if (-not $intoCnt.ContainsKey($owner)) { $intoCnt[$owner] = 0 }
                $intoCnt[$owner] = [int]$intoCnt[$owner] + 1
            }
        } elseif ($ra -and ($ra -notmatch $privPtn)) {
            if (-not $foreignCnt.ContainsKey($pid0)) { $foreignCnt[$pid0] = 0 }
            $foreignCnt[$pid0] = [int]$foreignCnt[$pid0] + 1
        }
    }

    foreach ($p in $allProcs) {
        $path = Get-ProcPath $p
        if ([string]::IsNullOrWhiteSpace($path)) { continue }
        $dir = ''
        try { $dir = [System.IO.Path]::GetDirectoryName($path) } catch { $dir = '' }

        $hits = New-Object System.Collections.ArrayList
        # 认定条件（v11.0 起）：强证据任一成立，或者弱证据凑够 2 条。
        #   强证据 = 白名单名称 / 引擎模块 / 本地代理中转 —— 这三样都很难碰巧成立。
        #   弱证据 = 窗口标题像加速器 / exe 路径含加速器字样 / 同目录躺着 xxx_booster.exe。
        # 弱证据必须两条：标题能仿（浏览器打开一个「XX加速器」的网页标题就中），
        # 路径能凑巧，单看一条都容易误报 —— 开发助手（DSH）自己的会话标题就误报过一次。
        $strong = $false
        $isVpn   = $false   # 名字 / 模块像 VPN（v11.2）
        $isAccel = $false   # 名字像游戏加速器
        $weakCnt = 0

        # ① 名称
        # 先判 VPN 名字：$AccelProcHints 里本来就带 vpn|clash|v2ray 这类词，
        # 若先判加速器会把 Clash / Tailscale 一律记成「游戏加速器」。
        if (($path -match $VpnProcHints) -or ($dir -match $VpnProcHints)) { [void]$hits.Add('VPN 名称'); $strong = $true; $isVpn = $true }
        if (($path -match $AccelProcHints) -or ($dir -match $AccelProcHints)) {
            [void]$hits.Add('名称'); $strong = $true
            if (-not $isVpn) { $isAccel = $true }   # 名字同时像 VPN 的（如 openvpn），只记 VPN，不重复记加速器
        }

        # ② 窗口标题
        $win = 0
        try { $win = [int]$p.MainWindowHandle } catch { $win = 0 }
        if ($win -ne 0) {
            $ti = ''
            try { $ti = [string]$p.MainWindowTitle } catch { $ti = '' }
            $pname = ''
            try { $pname = [string]$p.ProcessName } catch { $pname = '' }
            # 浏览器 / 编辑器 / 自己人一律不看标题：它们的标题是网页或文档标题，仿得出来。
            if ($ti -and ($ti -match $AccelTitleHints) -and ($pname -notmatch $AccelTitleDeny)) {
                [void]$hits.Add(('标题「{0}」' -f $ti)); $weakCnt++
            }
        }

        # ②b exe 路径里带加速器字样（jsq / jiasu / booster / vpn …）。弱证据。
        if ($path -match $AccelPathTokens) { [void]$hits.Add('路径含加速器字样'); $weakCnt++ }

        # ②c 同目录里躺着加速引擎的 exe（xiaoyao_booster.exe、*accel*.exe 这类）。弱证据。
        #     只对「有窗口」的进程查：无窗口的 helper 一大把，逐个列目录没必要；
        #     而每个加速器的主客户端一定有窗口，查它一个就够。结果按目录缓存。
        if ($win -ne 0 -and $dir) {
            if ($null -eq $myDirCache) { $myDirCache = @{} }
            if (-not $myDirCache.ContainsKey($dir)) {
                $sib = @()
                try {
                    $sib = @(Get-ChildItem -LiteralPath $dir -Filter '*.exe' -File -ErrorAction SilentlyContinue |
                             Where-Object { $_.Name -match $AccelSiblingExes } | ForEach-Object { $_.Name })
                } catch { $sib = @() }
                $myDirCache[$dir] = $sib
            }
            if (@($myDirCache[$dir]).Count -gt 0) {
                [void]$hits.Add(('同目录有 {0}' -f (@($myDirCache[$dir]) -join '、'))); $weakCnt++

        # ②d 父进程链：父进程本身已经像加速器 / VPN，这个子进程也算一份弱证据。
        #     逍遥的 xiaoyao_booster.exe 就是 XaoYao.exe 用 --config-stdin 拉起来的；
        #     Electron 型界面（主进程拉一堆子进程）同理。只往上爬 3 层，再高就没意义了。
        $myPid0 = 0
        try { $myPid0 = [int]$p.Id } catch { $myPid0 = 0 }
        if ($myPid0 -gt 0 -and $parentOf.ContainsKey($myPid0)) {
            $hopPid = [int]$parentOf[$myPid0]
            $hop    = 0
            while ($hopPid -gt 0 -and $hop -lt 3) {
                if ($cheapAccel.ContainsKey($hopPid)) {
                    $hopName = ''
                    if ($procById.ContainsKey($hopPid)) { $hopName = [string]$procById[$hopPid].ProcessName }
                    if (-not $hopName) { $hopName = ('PID ' + $hopPid) }
                    [void]$hits.Add(('父进程是 {0}' -f $hopName)); $weakCnt++
                    break
                }
                if (-not $parentOf.ContainsKey($hopPid)) { break }
                $hopPid = [int]$parentOf[$hopPid]
                $hop++
            }
        }
            }
        }

        # ③ 引擎模块：这个进程自己加载了哪家 SDK 的公共组件。
        #    直接看已加载的模块，比翻目录靠谱 —— 各家 SDK 的目录深浅不一
        #    （TT语音在 accel_sdk\sdk_x64\、鲜牛在 mode_ss\），翻目录会漏；
        #    而只要它在跑，这些 DLL 一定挂在它自己的模块表里。
        #    只对「有窗口 / 名字已命中 / 有网络活动」的进程查：全查一遍实测 3.0 秒，
        #    圈定范围后实测约 0.4 秒。
        $myId = 0
        try { $myId = [int]$p.Id } catch { $myId = 0 }
        $scanMods = $false
        if ($win -ne 0) { $scanMods = $true }
        if ($hits.Count -gt 0) { $scanMods = $true }
        if ($myId -gt 0 -and $foreignCnt.ContainsKey($myId)) { $scanMods = $true }
        if ($myId -gt 0 -and $listenPids.ContainsKey($myId)) { $scanMods = $true }
        if ($scanMods) {
            $modHits = @()
            $modPathHit = ''
            # 模块表读取是本函数最贵的一步：一轮里 Get-AccelProcess 会被调 5 次，
            # 同一批进程会被反复扫 5 遍（实测单次扫全部候选约 4 秒 → 一轮十几秒）。
            # 模块只在进程启动时加载，一轮之内不会变，所以按 pid 缓存一次就够。
            # 缓存随每轮快照一起清空（Initialize-RoundSnapshot），不会带入上一轮的旧结果。
            $scanCached = $null
            if ($myId -gt 0) {
                try { if ($script:ModScanCache.ContainsKey($myId)) { $scanCached = $script:ModScanCache[$myId] } } catch { $scanCached = $null }
            }
            if ($scanCached) {
                $modHits    = @($scanCached.Hits)
                $modPathHit = [string]$scanCached.Path
                if ($scanCached.Vpn) { $isVpn = $true }
            } else {
                try {
                    foreach ($m in $p.Modules) {
                        $mn = ''
                        try { $mn = [System.IO.Path]::GetFileName([string]$m.FileName) } catch { $mn = '' }
                        if (-not $mn) { continue }
                        # 模块路径归属：这个 DLL 是从哪个目录加载的。比「零件名」更硬 ——
                        # 完全自研 SDK 的新厂商零件名认不出，但 DLL 的安装路径出卖它。
                        # 只认不在 Windows 目录下的路径：系统 DLL 里也有一堆带 accel / proxy 字样的。
                        $mp = ''
                        try { $mp = [string]$m.FileName } catch { $mp = '' }
                        if ($mp -and ($mp -notmatch '(?i)^[a-z]:\\windows\\') -and ($mp -match $AccelOrVpnPathTokens)) {
                            if (-not $modPathHit) { $modPathHit = $mp }
                            # 同一个 DLL，路径里是 VPN 技术词（clash / wireguard / sing-box …）就记 VPN 类型
                            if ($mp -match $VpnPathTokens) { $isVpn = $true }
                        }
                        if ($AccelEngineFiles -contains $mn.ToLower()) {
                            if ($modHits -notcontains $mn) { $modHits += $mn }
                            # Wintun 是 WireGuard 系 VPN 的隧道网卡驱动，游戏加速器不用它 —— 见到就记 VPN
                            if ($mn.ToLower() -in @('wintun.dll', 'libwintun.dll', 'wireguard.dll')) { $isVpn = $true }
                        }
                    }
                } catch { $modHits = @() }   # 有的进程（受保护 / 别的会话）读不到模块表，跳过就是
                if ($myId -gt 0) {
                    try { $script:ModScanCache[$myId] = [pscustomobject]@{ Hits = @($modHits); Path = $modPathHit; Vpn = $isVpn } } catch { $null = $_ }
                }
            }
            # 两条独立证据：认出了公共零件（引擎）、或认出了「DLL 来自加速器目录」。
            # 原来把「路径命中」嵌在「零件命中」里面，导致只有路径命中时反而什么都没记 —— 已拆开。
            if ($modHits.Count -gt 0) {
                [void]$hits.Add(('引擎 {0}' -f ($modHits -join ' + ')))
                $strong = $true
            }
            if ($modPathHit) {
                [void]$hits.Add(('模块来自加速器目录（{0}）' -f [System.IO.Path]::GetFileName($modPathHit)))
                $strong = $true
            }
        }
        # ④ 本地代理中转：有别的进程连进它在本机的回环端口。
        #    这一条分两档，是 2026-11-29 实测逍遥之后才分开的：
        #      · 只算弱证据（1 分）：迅雷、Steam 也有别的进程连它们的回环端口，但这条确实说明
        #        「这个进程在当本地代理」。逍遥的 xiaoyao_booster.exe 就靠这一分才列得出来 ——
        #        它没窗口、没 SDK 模块、也没日志，光靠路径只有 1 分，凑不到 2 分就不显示。
        #      · 同时在境外有 ≥3 条连接，才算强证据：那才像「把流量转出去」的加速器。
        if ($myId -gt 0 -and $intoCnt.ContainsKey($myId) -and [int]$intoCnt[$myId] -ge 1) {
            $fc = 0
            if ($foreignCnt.ContainsKey($myId)) { $fc = [int]$foreignCnt[$myId] }
            if ($fc -ge 3) {
                [void]$hits.Add(('本地代理中转（{0} 个进程连入、{1} 条境外连接）' -f $intoCnt[$myId], $fc))
                $strong = $true
            } else {
                [void]$hits.Add(('本地代理（{0} 个进程连入）' -f $intoCnt[$myId]))
                $weakCnt++
            }
        }

        if (-not $strong -and $weakCnt -lt 2) { continue }

        # 类型：游戏加速器 / VPN / 两者都像。冬月 2026-11-29 要求识别范围不能只限游戏加速器。
        $kindType = '加速器'
        if ($isVpn -and -not $isAccel) { $kindType = 'VPN' }
        elseif ($isVpn -and $isAccel)  { $kindType = '加速器+VPN' }

        # 状态：这进程到底是「软件开着」还是「只是后台服务在跑」。
        # 判据只有两条，都骗不了人：
        #   会话 0 = Windows 服务会话，跑在这儿的不可能是一个有人打开了的界面；
        #   主窗口句柄非 0 = 真有窗口，那就是软件开着。
        $sid = 1
        try { $sid = [int]$p.SessionId } catch { $sid = 1 }
        $kind = '无界面'
        if ($win -ne 0) { $kind = '已打开（有窗口）' }
        elseif ($sid -eq 0) { $kind = '后台服务（软件没打开）' }
        [void]$res.Add([pscustomobject]@{
            Id        = $myId
            Name      = $p.ProcessName
            Path      = $path
            SessionId = $sid
            HasWindow = $win
            Kind      = $kind
            Why       = ($hits -join '；')
            Type      = $kindType
            Vpn       = $isVpn
        })
    }

    # 按 exe 路径归并：Electron / Chromium 一家会起 5-8 个同名进程，它们的 exe 路径完全一样。
    # 这里以前写的是 `Sort-Object -Property Path -Unique`，会把同路径的其它实例全丢掉，
    # 而丢掉哪一个是不确定的 —— 迅雷 6 个 xlacc.exe 里只有 1 个有窗口，结果经常留下一个
    # 没窗口的 helper，界面上明明开着却显示「无界面」。冬月 2026-11-27 报的就是这个。
    # 现在的规则：同一路径的所有实例里，只要有一个带窗口就算「已打开（有窗口）」，并记下实例数。
    # 依据取并集，别让没窗口的实例把证据丢了。
    $merged = New-Object System.Collections.ArrayList
    foreach ($g in @($res | Group-Object -Property Path)) {
        $items = @($g.Group)
        $kind = '无界面'
        if (@($items | Where-Object { [int]$_.HasWindow -ne 0 }).Count -gt 0) { $kind = '已打开（有窗口）' }
        elseif (@($items | Where-Object { [int]$_.SessionId -eq 0 }).Count -gt 0) { $kind = '后台服务（软件没打开）' }
        $hero = @($items | Where-Object { [int]$_.HasWindow -ne 0 })[0]
        if (-not $hero) { $hero = $items[0] }
        $whyList = @()
        foreach ($it in $items) {
            foreach ($one in ([string]$it.Why -split '；')) {
                if ($one -and ($whyList -notcontains $one)) { $whyList += $one }
            }
        }
        [void]$merged.Add([pscustomobject]@{
            Id        = [int]$hero.Id
            Type      = $(if (@($items | Where-Object { [string]$_.Type -eq '加速器+VPN' }).Count -gt 0) { '加速器+VPN' }
                          elseif (@($items | Where-Object { [string]$_.Type -eq 'VPN' }).Count -gt 0 -and @($items | Where-Object { [string]$_.Type -eq '加速器' }).Count -gt 0) { '加速器+VPN' }
                          elseif (@($items | Where-Object { [string]$_.Type -eq 'VPN' }).Count -gt 0) { 'VPN' }
                          else { '加速器' })
            Name      = [string]$hero.Name
            Path      = [string]$hero.Path
            SessionId = [int]$hero.SessionId
            HasWindow = [int]$hero.HasWindow
            Kind      = $kind
            Count     = $items.Count
            Why       = ($whyList -join '；')
        })
    }
    return @($merged | Sort-Object -Property Path)
}

function Get-AccelAdapterList {
    <#  读 加速器适配\*.ini。目录不存在就返回空 —— 这是可选增强层，不是必需。 #>
    $list = New-Object System.Collections.ArrayList
    if (-not (Test-Path $AccelAdapterDir)) { return @() }
    foreach ($f in @(Get-ChildItem -Path $AccelAdapterDir -Filter '*.ini' -File -ErrorAction SilentlyContinue)) {
        $map = @{}
        foreach ($ln in @([System.IO.File]::ReadAllLines($f.FullName))) {
            $t = ([string]$ln).Trim()
            if ($t -eq '' -or $t.StartsWith(';') -or $t.StartsWith('#')) { continue }
            $eq = $t.IndexOf('=')
            if ($eq -le 0) { continue }
            $k = $t.Substring(0, $eq).Trim().ToLower()
            $v = $t.Substring($eq + 1).Trim()
            if ($k) { $map[$k] = $v }
        }
        if (-not $map['name']) { $map['name'] = [System.IO.Path]::GetFileNameWithoutExtension($f.Name) }
        $map['file'] = $f.FullName
        [void]$list.Add([pscustomobject]$map)
    }
    return @($list)
}

function Convert-LogChunk {
    <#  日志尾巴的解码：先按 UTF-8，出现替换字符就退回 GBK 936。 #>
    param([byte[]]$Bytes)
    if (-not $Bytes -or $Bytes.Length -eq 0) { return '' }
    $s = [System.Text.Encoding]::UTF8.GetString($Bytes)
    if ($s.IndexOf([char]0xFFFD) -ge 0) { $s = [System.Text.Encoding]::GetEncoding(936).GetString($Bytes) }
    return $s
}

function Get-LogTailText {
    <#  只读文件尾巴，不把几百 MB 的日志整个读进内存。 #>
    param([string]$Path, [int]$MaxBytes = 32768)
    $fs = $null
    try {
        $fs = [System.IO.File]::Open($Path, 'Open', 'Read', 'ReadWrite')
        $len = $fs.Length
        if ($len -le 0) { return '' }
        $take = [int64][Math]::Min([int64]$MaxBytes, [int64]$len)
        [void]$fs.Seek(($len - $take), 'Begin')
        $buf = New-Object byte[] $take
        $n = $fs.Read($buf, 0, [int]$take)
        if ($n -le 0) { return '' }
        $slice = New-Object byte[] $n
        [Array]::Copy($buf, $slice, $n)
        return (Convert-LogChunk -Bytes $slice)
    } catch {
        return ''
    } finally {
        if ($fs) { $fs.Dispose() }
    }
}

function Test-LogLooksEncrypted {
    <#  整段都是 base64、几乎没有换行 —— 那是加密过的日志，解不出东西，跳过。
        实测：雷神 的 Logic.log 就是这种。 #>
    param([string]$Text)
    if ([string]::IsNullOrEmpty($Text)) { return $false }
    $t = $Text.Trim()
    if ($t.Length -lt 40) { return $false }
    $head = $t.Substring(0, [Math]::Min(400, $t.Length))
    $b64 = ([regex]::Matches($head, '[A-Za-z0-9+/=]')).Count
    $space = ([regex]::Matches($head, '\s')).Count
    return (($b64 / $head.Length) -gt 0.97 -and $space -lt 2)
}

function Get-AccelDiscoverRoot {
    <#  猜日志可能在哪：正在跑的加速器进程的 exe 目录、它的上一层、
        以及 AppData / ProgramData 下跟进程同名的目录。 #>
    param([object]$OnlyProc = $null)

    $roots = New-Object System.Collections.ArrayList
    $plist = @(Get-AccelProcess)
    if ($OnlyProc) { $plist = @($OnlyProc) }
    foreach ($pr in $plist) {
        $exe = Get-ProcPath $pr
        if ([string]::IsNullOrWhiteSpace($exe)) { continue }
        $dir = ''
        try { $dir = [System.IO.Path]::GetDirectoryName($exe) } catch { $dir = '' }
        if ([string]::IsNullOrWhiteSpace($dir)) { continue }
        $nm0 = [System.IO.Path]::GetFileNameWithoutExtension($exe)
        $up = ''
        try { $up = [System.IO.Path]::GetDirectoryName($dir) } catch { $up = '' }
        # 什么时候才把「上一层」也当根：
        #   exe 直接躺在厂商根目录下（上一层就是 jsqcs 这种装了十几家的公共目录），
        #   一旦把 jsqcs 当根递归搜，会搜到**别人家**的新日志，张冠李戴。
        #   2026-11-29 实测：逍遥加速器被配上 CC 的 NetworkMode.log，就是这条引起的。
        # 所以只有这两种情况才带上层：
        #   ① 上层目录名跟 exe 同名（leigod\leigod.exe 那种）
        #   ② 当前目录是 bin / program / x64 这类子目录（说明上层才是产品根）
        $keepUp = $false
        $leaf = ''
        try { $leaf = [System.IO.Path]::GetFileName($dir) } catch { $leaf = '' }
        $upLeaf = ''
        try { $upLeaf = [System.IO.Path]::GetFileName($up) } catch { $upLeaf = '' }
        if ($leaf -match '(?i)^(bin|program|programs|x64|x86|app|apps|application|dist|client|core|exe)$') { $keepUp = $true }
        if ($upLeaf -and $nm0 -and ($upLeaf -eq $nm0)) { $keepUp = $true }
        foreach ($r in @($dir, $(if ($keepUp) { $up } else { '' }))) {
            if (-not [string]::IsNullOrWhiteSpace($r) -and -not $roots.Contains($r)) { [void]$roots.Add($r) }
        }
        $nm = [System.IO.Path]::GetFileNameWithoutExtension($exe)
        foreach ($base in @($env:LOCALAPPDATA, $env:APPDATA, $env:ProgramData)) {
            if ([string]::IsNullOrWhiteSpace($base)) { continue }
            foreach ($cand in @((Join-Path $base $nm), (Join-Path $base ([string]$pr.Name)))) {
                if ((Test-Path $cand) -and -not $roots.Contains($cand)) { [void]$roots.Add($cand) }
            }
        }
    }
    return @($roots)
}

function Get-AccelLogCandidate {
    <#  在一堆根目录里挑「最像加速器日志」的文件。排序不靠厂商知识，靠四件事：
        在 log 目录里、名字像主日志、最近改过、不是加密的。 #>
    param([string[]]$Roots = @(), [int]$Depth = 5, [int]$MaxCount = 5, [int]$WithinHours = 48)
    $badDir   = 'cef_cache|\\cache\\|crashpad|CrashReport|webview2|\\skin\\|\\locale\\|shader|\\d3d|\\temp\\'
    $badName  = 'route-sdk|tornado|\baccess\b|install|update|webview|favorite|settings|diagnostic|crash|setup|uninst|telemetry|license'
    $goodName = 'accel|acceler|main|app_|client|engine|logic|ping|node|route|session|net|proxy'
    $isLogDir = '(?i)\\(log|logs|llogs|acc_log|accellog)(\\|$)'
    $cut = (Get-Date).AddHours(-$WithinHours)
    $now = Get-Date
    $pack = New-Object System.Collections.ArrayList
    foreach ($r in @($Roots)) {
        if ([string]::IsNullOrWhiteSpace($r) -or -not (Test-Path -LiteralPath $r)) { continue }
        # 以前只扫 *.log —— 古怪的日志叫 jsqlog.txt，于是它永远搜不到（2026-11-29 发现）。
        # 加 *.txt，但要求文件名本身像日志（log / accel / jsq / main / client / engine），
        # 否则会把 settings.txt / readme.txt 这种也收进来。
        $candFiles = @()
        $candFiles += @(Get-ChildItem -LiteralPath $r -Recurse -Depth $Depth -File -Filter '*.log' -ErrorAction SilentlyContinue)
        $candFiles += @(Get-ChildItem -LiteralPath $r -Recurse -Depth $Depth -File -Filter '*.txt' -ErrorAction SilentlyContinue |
                        Where-Object { $_.Name -match '(?i)(log|accel|jsq|main|client|engine)' })
        foreach ($f in $candFiles) {
            if ($f.Length -lt 64 -or $f.Length -gt 20MB) { continue }
            if ($f.LastWriteTime -lt $cut) { continue }
            if ($f.FullName -match $badDir) { continue }
            $score = 0
            if ($f.DirectoryName -match $isLogDir) { $score += 3 }
            if ($f.Name -match $goodName) { $score += 2 }
            if ($f.Name -match $badName) { $score -= 4 }
            if ($f.DirectoryName -match $badName) { $score -= 2 }
            if ($f.Length -ge 1024) { $score += 1 }
            $ageH = ($now - $f.LastWriteTime).TotalHours
            if ($ageH -le 6) { $score += 2 } elseif ($ageH -le 48) { $score += 1 }
            $tail = Get-LogTailText -Path $f.FullName
            if (Test-LogLooksEncrypted -Text $tail) { continue }
            if ($tail -match '\d{1,3}(\.\d{1,3}){3}') { $score += 1 }
            [void]$pack.Add([pscustomobject]@{
                Path = $f.FullName; Score = $score
                Modified = $f.LastWriteTime; Size = [int64]$f.Length
            })
        }
    }
    return @($pack | Sort-Object -Property Score, Modified -Descending | Select-Object -First $MaxCount)
}

function Get-AccelDiscoveredLog {
    <#  进程反查路径：认出了加速器进程，但还没有它的适配器时，自动找出它的日志并记下来。
        结果 10 分钟缓存一次，避免每 20 秒一轮都去扫盘。
        缓存文件：加速器适配\_发现缓存.txt，每行「进程名|日志路径|发现时间」。 #>
    if ($script:DiscoveryTime -and ((Get-Date) - $script:DiscoveryTime).TotalMinutes -lt 10) {
        return @($script:DiscoveredLogs)
    }
    $script:DiscoveryTime = Get-Date
    $acc = New-Object System.Collections.ArrayList

    $cacheFile = Join-Path $AccelAdapterDir '_发现缓存.txt'
    $cache = @{}
    if (Test-Path -LiteralPath $cacheFile) {
        foreach ($ln in @([System.IO.File]::ReadAllLines($cacheFile))) {
            $x = ([string]$ln).Trim()
            if ([string]::IsNullOrWhiteSpace($x) -or $x.StartsWith('#')) { continue }
            $c = $x -split '\|'
            if ($c.Count -ge 2) { $cache[$c[0].Trim()] = $c[1].Trim() }
        }
    }

    # 已经有适配器的进程不进这张表 —— 这一节的标题就是「还缺适配器」，
    # 把已经能被正常读日志的家列在这里只会让人以为适配坏了（2026-11-29 冬月问「为什么只有 CC 和 TM」）。
    $adapted = @{}
    foreach ($ad0 in @(Get-AccelAdapterList)) {
        foreach ($q0 in @(([string]$ad0.process) -split '\|')) {
            $nm0b = [System.IO.Path]::GetFileNameWithoutExtension($q0.Trim()).ToLower()
            if ($nm0b) { $adapted[$nm0b] = [string]$ad0.name }
        }
    }

    $procs = @(Get-AccelProcess)
    $dirty = $false
    foreach ($pr in $procs) {
        if ([string]$pr.Name -match '(?i)crashpad') { continue }
        if ($adapted.ContainsKey(([string]$pr.Name).ToLower())) { continue }
        # 再跳过「后台服务（软件没打开）」这类进程：
        # 迅游的 XYProtectService 是随系统启动的服务，加速器关了它也不退，
        # 不跳过的话「自动找到的日志」这一节会永远被它的 xunyou_acc.log 刷屏，
        # 状态栏还会挂一句「自动找到了 XYProtectService 的日志…但还没有它的适配器」的噪音。
        if ([string]$pr.Kind -eq '后台服务（软件没打开）') { continue }
        # 名字一看就是 helper / 服务的也跳过（迅游的 XYServiceLink 是会话 1 的无界面进程，
        # Kind 只判得出「无界面」，不能像主程序那样当候选）。
        $pn0 = [string]$pr.Name
        if ($pn0 -match '(?i)crashpad|servicelink|protect|helper|cloudsyn|_ball|launcher|installer|update|uninst|webhelper|sentry') { continue }
        $hit = ''
        if ($cache.ContainsKey([string]$pr.Name)) {
            $cp = [string]$cache[[string]$pr.Name]
            if ($cp -and (Test-Path -LiteralPath $cp)) { $hit = $cp }
        }
        if (-not $hit) {
            $roots = @(Get-AccelDiscoverRoot -OnlyProc $pr)
            $cand = @(Get-AccelLogCandidate -Roots $roots -MaxCount 3)
            if ($cand.Count -gt 0) {
                $hit = [string]$cand[0].Path
                $cache[[string]$pr.Name] = $hit
                $dirty = $true
            }
        }
        if ($hit) {
            $dup = $false
            foreach ($e in $acc) { if ([string]$e.Path -eq $hit) { $dup = $true; break } }
            if (-not $dup) { [void]$acc.Add([pscustomobject]@{ Proc = [string]$pr.Name; Path = $hit }) }
        }
    }

    if ($dirty) {
        try {
            if (-not (Test-Path $AccelAdapterDir)) { [void](New-Item -ItemType Directory -Path $AccelAdapterDir -Force) }
            $lines = @('# 日志路径自动发现缓存（删掉这个文件，下次会重新找一遍）')
            foreach ($k in ($cache.Keys | Sort-Object)) {
                $lines += ('{0}|{1}|{2}' -f $k, [string]$cache[$k], (Get-Date -Format 'yyyy-MM-dd HH:mm'))
            }
            [System.IO.File]::WriteAllLines($cacheFile, $lines, $Utf8Bom)
        } catch { $null = $_ }
    }
    $script:DiscoveredLogs = @($acc)
    return @($script:DiscoveredLogs)
}
# ---------------------------------------------------------------------------
# 日志路径「自动发现」+ 学习缓存（v11.9）
#
# 背景：2026-11-29 冬月提的 —— 适配器里的日志路径原来写死成本机绝对路径
#   例：logpath=%ProgramFiles%\某加速器\logs\yyy.log
# 换台电脑就不通用，开源出去更没人能用。实测那台机器上 16 个适配器：
#   只要知道「进程 exe 名」和「日志文件名」，从 exe 所在目录往下找就能找全，
#   16 家跑完总共 399 ms、每家 1~3 个候选，取 LastWriteTime 最新的那个就对上。
# 所以改成：官方 .ini 只写 logname（日志文件名/通配符），路径运行时自动发现；
#   发现成功就写进 加速器适配\_路径缓存.txt（不进 git），下次直接用，零开销。
# logpath 仍保留支持 —— 它是「人工覆盖项」，只在极特殊情况下才需要写。
# ---------------------------------------------------------------------------

function Get-AccelLogPathCache {
    <#  读 加速器适配\_路径缓存.txt → 哈希表（键 = 厂商名|日志名，值 = 绝对路径）。
        文件不存在 / 读不动就返回空表，绝不抛。 #>
    if ($null -ne $script:AccelLogPathCache) { return $script:AccelLogPathCache }

    $map = @{}
    $cf = Join-Path $AccelAdapterDir '_路径缓存.txt'
    if (Test-Path -LiteralPath $cf) {
        try {
            foreach ($line in [IO.File]::ReadAllLines($cf)) {
                if ([string]::IsNullOrWhiteSpace($line)) { continue }
                $cols = $line -split "`t"
                if ($cols.Count -lt 3) { continue }
                $map[($cols[0].Trim() + '|' + $cols[1].Trim())] = $cols[2].Trim()
            }
        } catch { $map = @{} }
    }
    $script:AccelLogPathCache = $map
    return $map
}

function Save-AccelLogPathCache {
    <#  记住「这家 + 这个日志名 → 这条路径」。写失败不影响主流程。 #>
    param([string]$Vendor, [string]$Name, [string]$Path)
    if ([string]::IsNullOrWhiteSpace($Vendor) -or [string]::IsNullOrWhiteSpace($Name) -or [string]::IsNullOrWhiteSpace($Path)) { return }
    $map = Get-AccelLogPathCache
    $ckey = $Vendor + '|' + $Name
    if ($map.ContainsKey($ckey) -and ([string]$map[$ckey]) -eq $Path) { return }   # 没变就不重写文件
    $map[$ckey] = $Path
    $script:AccelLogPathCache = $map
    try {
        $lines = New-Object System.Collections.Generic.List[string]
        $lines.Add('# 加速器日志路径缓存（自动生成，不进 git）—— 删掉不影响功能，只是下次要重新找一遍')
        $lines.Add('# 格式：厂商<TAB>日志名<TAB>绝对路径<TAB>记录时间')
        $now = (Get-Date).ToString('yyyy-MM-dd HH:mm')
        foreach ($kk in ($map.Keys | Sort-Object)) {
            $parts = $kk.Split('|')
            $lines.Add(('{0}{1}{2}{1}{3}{1}{4}' -f $parts[0], "`t", $parts[1], [string]$map[$kk], $now))
        }
        [IO.File]::WriteAllLines((Join-Path $AccelAdapterDir '_路径缓存.txt'), $lines, (New-Object Text.UTF8Encoding($false)))
    } catch { $null = $_ }
}

function Find-AccelLogAuto {
    <#  只给「进程 exe 路径」和「日志文件名」，返回找到的日志绝对路径；找不到返回 ''。
        -ExePath 供测试用（不传就按 ini 的 process 名问系统）。
        范围：exe 目录往下 6 层；exe 若在 bin/program/x64 这类子目录里再补一层安装根。
        多个候选取 LastWriteTime 最新。 #>
    param($Adapter, [string]$LogName, [string]$ExePath = '')

    if ([string]::IsNullOrWhiteSpace($LogName)) { return '' }

    $exes = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($ExePath)) { $exes.Add($ExePath) }
    else {
        foreach ($pn in (@([string]$Adapter.process) -split '\|')) {
            $nm = [System.IO.Path]::GetFileNameWithoutExtension($pn.Trim())
            if ([string]::IsNullOrWhiteSpace($nm)) { continue }
            foreach ($pr in @(Get-SnapProcessList | Where-Object { $_.ProcessName -eq $nm })) {
                $pp0 = Get-ProcPath $pr
                if ($pp0) { $exes.Add($pp0) }
            }
        }
    }
    if ($exes.Count -eq 0) { return '' }

    foreach ($exe in $exes) {
        if (-not (Test-Path -LiteralPath $exe)) { continue }
        $edir = [System.IO.Path]::GetDirectoryName($exe)
        if ([string]::IsNullOrWhiteSpace($edir)) { continue }

        $roots = New-Object System.Collections.Generic.List[string]
        $roots.Add($edir)
        if ([System.IO.Path]::GetFileName($edir) -match '(?i)^(bin|program|programs|x64|x86|app|dist|client|core|sdk|resources|launcher)$') {
            $up = [System.IO.Path]::GetDirectoryName($edir)
            if ($up -and (Test-Path -LiteralPath $up)) { $roots.Add($up) }
        }

        foreach ($base in $roots) {
            if (-not (Test-Path -LiteralPath $base)) { continue }
            $hit = @(Get-ChildItem -LiteralPath $base -Filter $LogName -File -Recurse -Depth 6 -ErrorAction SilentlyContinue |
                     Sort-Object -Property LastWriteTime -Descending) | Select-Object -First 1
            if ($hit) { return [string]$hit.FullName }
        }
    }
    return ''
}
function Resolve-AccelLogPath {
    <#  给一个适配器找它的日志文件：先看 ini 里写死的候选路径，再从进程 exe 附近找。 #>
    param($Adapter, [int]$Which = 1)
    # Which=2 时改看 ini 里的 logpath2 / logname2 —— 有的加速器把「状态」和「节点地址」
    # 写在两个文件里（biubiu：bbaddon.log 记状态，bbengine.log 记 bind 到的中转地址）。
    $pathKey = 'logpath'; $nameKey = 'logname'
    if ($Which -eq 2) { $pathKey = 'logpath2'; $nameKey = 'logname2' }
    $rawPath = [string]$Adapter.$pathKey
    $rawName = [string]$Adapter.$nameKey
    if ($Which -eq 2 -and [string]::IsNullOrWhiteSpace($rawPath) -and [string]::IsNullOrWhiteSpace($rawName)) { return '' }
    if (-not $Adapter) { return '' }

    # 1) ini 里写死的候选路径（支持 %环境变量%，用 | 分隔多个）
    if ($rawPath) {
        foreach ($p in (@([string]$rawPath) -split '\|')) {
            $q = [Environment]::ExpandEnvironmentVariables($p.Trim())
            if ([string]::IsNullOrWhiteSpace($q)) { continue }
            if (Test-Path $q) {
                try {
                    $hit = @(Resolve-Path $q)
                    # 通配符会命中多个（如 socket-*.log 每天一个），取修改时间最新的那个
                    if ($hit.Count -gt 1) {
                        $hit = @($hit | Sort-Object { (Get-Item $_.Path).LastWriteTime } -Descending)
                    }
                    return [string]$hit[0].Path
                } catch { return $q }
            }
        }
    }

    # 没声明日志文件名（纯 whenproc 型）就直接返回空 —— 绝不能退化成 '*.log' 去瞎猜：
    # 2026-11-29 实测就是这么把别家的日志认成「逍遥加速器」的，还让开发助手（DSH）自己继承了 CC 的日志。
    if ([string]::IsNullOrWhiteSpace($rawName)) { return '' }
    $logName = [string]$rawName
    $vendorName = [string]$Adapter.name

    # 2) 学过的路径（加速器适配\_路径缓存.txt）—— 文件还在就直接用，零开销
    $pathCache = Get-AccelLogPathCache
    $cacheK = $vendorName + '|' + $logName
    if ($pathCache.ContainsKey($cacheK)) {
        $cachedPath = [string]$pathCache[$cacheK]
        if ($cachedPath -and (Test-Path -LiteralPath $cachedPath)) {
            # 例外：「按日期轮转」的日志（迅雷 / 给梨的 app_2026-11-27.log 这种）每天换一个新文件，
            # 旧文件永远还在 —— 直接返回缓存就会一直读昨天那份，表现是「明明在加速却显示未加速」。
            # 2026-11-29 实测踩到：两家都因此卡在 11-27 的文件上。所以命中缓存后仍要在同目录里
            # 按 LastWriteTime 取一次最新，换了就更新缓存。目录扫描只是一次浅层枚举，开销可忽略。
            $cachedDir = [System.IO.Path]::GetDirectoryName($cachedPath)
            if ($cachedDir -and (Test-Path -LiteralPath $cachedDir)) {
                $newer = @(Get-ChildItem -LiteralPath $cachedDir -Filter $logName -File -ErrorAction SilentlyContinue |
                           Sort-Object -Property LastWriteTime -Descending) | Select-Object -First 1
                if ($newer -and ([string]$newer.FullName -ne $cachedPath)) {
                    Save-AccelLogPathCache -Vendor $vendorName -Name $logName -Path ([string]$newer.FullName)
                    return [string]$newer.FullName
                }
            }
            return $cachedPath
        }
    }

    # 3) 自动发现：从进程 exe 所在目录往下找日志文件名。
    #    v11.9 起这是**主路径**：官方 .ini 里不再写死绝对路径，换台电脑也能直接用。
    $autoPath = Find-AccelLogAuto -Adapter $Adapter -LogName $logName
    if ($autoPath) {
        Save-AccelLogPathCache -Vendor $vendorName -Name $logName -Path $autoPath
        return $autoPath
    }

    return ''
}

function Read-AccelLogState {
    <#  按 ini 里给的正则解析日志。规则缺哪条就不填哪个字段，绝不猜。 #>
    param($Adapter, [string]$Path)
    $st = [pscustomobject]@{
        Connected = $false; Mode = ''; Game = ''; Region = ''
        Node = ''; Server = ''; EgressIp = ''; Note = ''
    }
    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path $Path)) {
        $st.Note = '没找到日志文件'
        return $st
    }
    if (-not $Adapter.on) {
        $st.Note = '适配器没定义「加速成功」的匹配规则'
        return $st
    }

    # 注意：有的加速器（奇游）会一直握着日志句柄，[IO.File]::ReadAllLines 会报
    # "being used by another process"。所以这里用 FileShare.ReadWrite 自己开流，
    # 和 Get-LogTailText 保持一致的宽容度。
    # 大日志只读「会话开始之后」那一段：迅雷那类加速器一小时能写两三万行
    # （route-sdk.log 一天下来能到十几 MB），整文件读一遍再全量跑正则会让每轮采样
    # 多花好几秒，而且会越跑越慢。
    # 做法：先试读尾部 1 MB，找不到「开始/停止」标记就把窗口翻一倍（最多 32 MB）。
    # 找到标记就够了 —— 标记之后到文件末尾，正好是当前这一轮会话。
    $onRe  = [string]$Adapter.on
    $offRe = [string]$Adapter.off
    $allLines = @()
    try {
        $fs = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        try {
            $len = $fs.Length
            $win = 1048576
            if ($script:LogWin -and $script:LogWin.ContainsKey($Path)) { $win = [int]$script:LogWin[$Path] }
            while ($true) {
                $from = 0
                if ($len -gt $win) { $from = $len - $win }
                $buf = New-Object byte[] ([int]($len - $from))
                if ($from -gt 0) { [void]$fs.Seek($from, [System.IO.SeekOrigin]::Begin) }
                [void]$fs.Read($buf, 0, $buf.Length)
                $txt = Convert-LogChunk -Bytes $buf
                $hit = $false
                if ($onRe  -and $txt -match $onRe)  { $hit = $true }
                if (-not $hit -and $offRe -and $txt -match $offRe) { $hit = $true }
                if ($hit -or $from -le 0 -or $win -ge 33554432) { break }
                $win = $win * 2
            }
        } finally { $fs.Dispose() }
        if (-not $script:LogWin) { $script:LogWin = @{} }
        $script:LogWin[$Path] = $win
        $allLines = @($txt -split "`r?`n")
        # 从中间截断时首行是半截，丢掉，免得半行匹配出奇怪的字段
        if ($from -gt 0 -and $allLines.Count -gt 1) { $allLines = @($allLines | Select-Object -Skip 1) }
    } catch {
        $st.Note = ('日志被独占占用，读不出来：' + $_.Exception.Message)
        return $st
    }

    # 二进制日志（迅游的 sentry breadcrumb 是 msgpack 追加写、没有换行）按 UTF-8 解码会冒出
    # U+FFFD，Convert-LogChunk 于是整体退回 GBK；而 GBK 会把 "\xA9" + "a" 这种字节对并成一个
    # 汉字，把夹在中间的 ASCII 关键字吃掉 —— 结果 on/off 一条都匹配不上，被误判成「未加速」。
    # 兜底：ASCII 关键字一条都没命中时，改用 Latin-1（每个字节一对一映射成字符，ASCII 一字不丢）。
    if ($onRe -and $buf -and -not ($txt -match $onRe)) {
        try {
            $latin = [Text.Encoding]::GetEncoding(28591).GetString($buf)
            if ($latin -match $onRe) { $txt = $latin }
        } catch { $null = $_ }
    }
    $allLines = @($txt -split "`r?`n")
    $ev = New-Object System.Collections.ArrayList
    foreach ($ln in $allLines) {
        if ([string]::IsNullOrWhiteSpace($ln)) { continue }
        [void]$ev.Add(([string]$ln -replace '^\[[^\]]+\]\s*', ''))
    }
    # ── 可选：日志里带「为什么用不了」的提示（例如内核服务没装上、未付费拿不到节点）──
    # 只在「没在加速」时显示，免得加速正常时还挂着一条旧的失败信息。
    $hintNote = ''
    if ($Adapter.hint) {
        $hi = -1
        for ($i = 0; $i -lt $ev.Count; $i++) {
            if ($ev[$i] -match [string]$Adapter.hint) { $hi = $i }
        }
        if ($hi -ge 0) {
            $txt = [string]$Adapter.hintnote
            if ([string]::IsNullOrWhiteSpace($txt)) { $txt = ('日志里记着：' + $ev[$hi].Trim()) }
            elseif ($Matches.Count -gt 1 -and $txt.Contains('{0}')) { $txt = ($txt -f $Matches[1]) }
            $hintNote = $txt
        }
    }

    $onIdx = -1
    $offIdx = -1
    for ($i = 0; $i -lt $ev.Count; $i++) {
        if ($ev[$i] -match [string]$Adapter.on) { $onIdx = $i }
        if ($Adapter.off -and $ev[$i] -match [string]$Adapter.off) { $offIdx = $i }
    }
    if ($onIdx -lt 0) {
        # 一条加速记录都没有：最可能是「按日期轮转」的日志刚换到新文件（前一天 23:xx 开始的会话，
        # 0 点后新文件里还没有 startAcc）。给出说明，别让人以为是识别坏了。
        if ($hintNote) { $st.Note = $hintNote }
        elseif ($offIdx -lt 0) { $st.Note = '日志里没有「加速成功」记录（按日期轮转的日志可能刚换到新文件）' }
        return $st
    }
    if ($onIdx -lt $offIdx) { if ($hintNote) { $st.Note = $hintNote }; return $st }  # 最后一条状态是「停止」
    # 有些加速器的日志是「整段二进制追加、没有换行」的（迅游的 sentry breadcrumb 就是这样：
    # 整个文件只有一行）。这种日志里 on 和 off 会落在同一行，行号比不出先后 —— 改按字符位置比。
    if ($onIdx -eq $offIdx -and $offIdx -ge 0) {
        $mo = [regex]::Matches($txt, $onRe)
        $mf = [regex]::Matches($txt, $offRe)
        if ($mo.Count -gt 0 -and $mf.Count -gt 0) {
            if ($mo[$mo.Count - 1].Index -lt $mf[$mf.Count - 1].Index) {
                if ($hintNote) { $st.Note = $hintNote }
                return $st
            }
        }
    }
    $st.Connected = $true
    # 从「加速成功」倒着走回本轮开头，每个字段只认离它最近的一次
    for ($i = $onIdx; $i -ge 0; $i--) {
        $x = [string]$ev[$i]
        if (-not $st.Mode -and $Adapter.mode -and $x -match [string]$Adapter.mode) {
            $st.Mode = $Matches[1].Trim()
        }
        if (-not $st.Game -and $Adapter.game -and $x -match [string]$Adapter.game) {
            $st.Game = $Matches[1].Trim()
            if ($Matches.Count -gt 2) { $st.Region = ([string]$Matches[2]).Trim() }
        }
        # ini 里的 region= 单独给一个区服字段：有的厂商游戏名和区服是两个键
        #（迅雷是 game_name / game_area_name，奇游是 area:hk 这种）
        if (-not $st.Region -and $Adapter.region -and $x -match [string]$Adapter.region) {
            $st.Region = $Matches[1].Trim()
        }
        if (-not $st.Node -and $Adapter.node -and $x -match [string]$Adapter.node) {
            $st.Node = $Matches[1].Trim()
        }
        if (-not $st.Server -and $Adapter.server -and $x -match [string]$Adapter.server) {
            $st.Server = $Matches[1].Trim()
        }
        if (-not $st.EgressIp -and $Adapter.egress -and $x -match [string]$Adapter.egress) {
            $st.EgressIp = $Matches[1].Trim()
        }
        if ($Adapter.begin -and $x -match [string]$Adapter.begin) { break }
    }
    # 有的加速器把「出口 IP / 模式」写在「开始加速」之后的通知行里（例如雷神的 100008 notify=1，
    # 比开始命令晚约 1.5 秒），所以再从 on 行往后扫一遍，只补还空着的字段（先遇到的即离 on 最近的）。
    for ($i = $onIdx + 1; $i -lt $ev.Count; $i++) {
        $x = [string]$ev[$i]
        if (-not $st.Mode -and $Adapter.mode -and $x -match [string]$Adapter.mode) {
            $st.Mode = $Matches[1].Trim()
        }
        if (-not $st.Game -and $Adapter.game -and $x -match [string]$Adapter.game) {
            $st.Game = $Matches[1].Trim()
            if ($Matches.Count -gt 2) { $st.Region = ([string]$Matches[2]).Trim() }
        }
        if (-not $st.Region -and $Adapter.region -and $x -match [string]$Adapter.region) {
            $st.Region = $Matches[1].Trim()
        }
        if (-not $st.Node -and $Adapter.node -and $x -match [string]$Adapter.node) {
            $st.Node = $Matches[1].Trim()
        }
        if (-not $st.Server -and $Adapter.server -and $x -match [string]$Adapter.server) {
            $st.Server = $Matches[1].Trim()
        }
        if (-not $st.EgressIp -and $Adapter.egress -and $x -match [string]$Adapter.egress) {
            $st.EgressIp = $Matches[1].Trim()
        }
    }
    return $st
}

function Get-WfpAccelSignal {
    <#  第四层：WFP 型加速（只按进程过滤，不建网卡、不改路由）。
        典型：网易 UU 的 uunetfilter.sys、古怪的 net_filter.sys。
        这一层只能确认「客户端在跑」，确认不了「此刻是否在加速」—— 所以不当成「加速中」。 #>
    $wfpDrvHints = 'uunetfilter|uu ?nf|net_filter|netfilter ?wfp|nf ?wfp driver'
    $st = [pscustomobject]@{
        Running = $false
        Vendor  = ''
        Drivers = @()
        Procs   = @()
    }

    $drv = @()
    foreach ($d in @(Get-SnapDriverList)) {
        if ([string]$d.State -ne 'Running') { continue }
        $nm = [string]$d.Name
        $dn = [string]$d.DisplayName
        if (($nm -match $wfpDrvHints) -or ($dn -match $wfpDrvHints)) {
            $drv += ('{0}（{1}）' -f $nm, $dn)
        }
    }
    if ($drv.Count -eq 0) { return $st }

    # 只把「有窗口的客户端」当成「用户开着加速器」。
    # 不带这个过滤会出大错：迅游的 XYProtectService（会话 0 的常驻服务）和 XYServiceLink
    # 加速器关了也一直在跑，而 net_filter / uunetfilter / nfwfp 这几个 WFP 驱动
    # 是 Start=System/Manual、开机就常驻，于是「驱动在跑 + 有个像加速器的进程在跑」
    # 永远成立 —— 加速器退出后状态会一直卡在「已运行·WFP型」。
    # 实测：全部加速器关掉后仍报「已运行·WFP型」，就是这两个迅游后台进程在冒名。
    # 只把「真在用」的进程当成「用户开着加速器」：
    #   1) 有窗口的客户端  → 一定是有人在用
    #   2) 没窗口但不是 helper/服务（可能是最小化到托盘的主程序）→ 也算，否则一收托盘就误判成没开
    # helper / 常驻服务一律不算：迅游的 XYProtectService（会话 0）、XYServiceLink，
    # 各家 crashpad_handler、uu_ball、uu_cloudsyn、gglauncher 这些加速器关了也一直在跑，
    # 而 net_filter / uunetfilter / nfwfp 几个 WFP 驱动是 Start=System/Manual、开机就常驻，
    # 两者一凑「驱动在跑 + 有个像加速器的进程在跑」永远成立 ——
    # 那样加速器退出后状态会一直卡在「已运行·WFP型」（实测就是这两个迅游后台进程在冒名）。
    $wfpHelper = 'crashpad|helper|service|servicelink|protect|cloudsyn|_ball|launcher|installer|update|uninst|webhelper'
    $procs = @(Get-AccelProcess | Where-Object {
        if ([string]$_.Kind -eq '已打开（有窗口）') { return $true }
        $pn = [string]$_.Name
        if (-not $pn) { $pn = [string]$_.ProcessName }
        if ($pn -match ('(?i)' + $wfpHelper)) { return $false }
        return $true
    })
    if ($procs.Count -eq 0) { return $st }

    $names = @()
    foreach ($pr in $procs) {
        $n = [string]$pr.Name
        if (-not $n) { $n = [string]$pr.ProcessName }
        if ($n) { $names += $n }
    }

    $vendorGuess = ''
    foreach ($n in $names) {
        if     ($n -match '(?i)^uu')    { $vendorGuess = 'UU';   break }
        elseif ($n -match '(?i)guguai') { $vendorGuess = '古怪'; break }
        elseif ($n -match '(?i)xunyou') { $vendorGuess = '迅游'; break }
    }
    if (-not $vendorGuess) { $vendorGuess = '某个加速器' }

    $st.Running = $true
    $st.Vendor  = $vendorGuess
    $st.Drivers = $drv
    $st.Procs   = $names
    return $st
}

# ────────────────  推断节点：从进程连接表反推线路  ────────────────
#
# 为什么要这一层：
#   「加速后的出口 IP」本机拿不到 —— 那是对端看到的源地址。包离开本机时源地址还是内网地址，
#   公网那个值是运营商 / 加速器机房 NAT 之后才出现的，只有对端知道。
#   所以出口 IP 只能从加速器自己嘴里问（它写进日志才看得到；UU 那种是密文，问不到）。
#   但「连着哪个中继」本机能看见：加速器的 WFP 规则是「让指定进程的流量走它」，
#   那么被放行的进程，它的 TCP 连接表里就是中继地址 —— 查一下归属地就知道线路出到哪。
#
# 必须记住的局限：
#   1) 只对 TCP 有效。UDP 端点在 Windows 上不暴露远端地址，
#      所以 Apex / CS2 这类纯 UDP 的游戏本体看不到；能看到的是 Steam 客户端或加速器自己的连接。
#   2) 查到的是「中继」，不是「出口 IP」。中继在香港，不等于你已经以香港 IP 出门。
#   3) 一个进程常同时挂好几条连接，哪条承载游戏流量仍需人判断 —— 所以叫「推断」。
#
# 联网查询：只用 http://ip-api.com（免费、无 key、返回中文地名），一次一个 IP。
#   为了不拖慢采样、也避开它的限速：每轮最多查 3 个「没查过」的 IP；查过就缓存到
#   加速器适配\_节点缓存.txt（30 天有效），之后完全离线。查失败也记 30 分钟，免得
#   断网时每轮都去撞 6 秒超时、把采样拖垮。
#   不想让脚本联网：把 $RelayQueryLimit 改成 0。
$RelayProcHints   = 'steam|r5a?pex|cs2|dota2|tslgame|LeagueClient|valorant|Overwatch|YuanShen|GenshinImpact|StarRail|epicgameslauncher|Battle\.net|EADesktop|Origin'
$RelayCacheFile   = Join-Path $AccelAdapterDir '_节点缓存.txt'
$RelayQueryLimit  = 3
$script:GeoMem    = @{}
$script:GeoFile   = $null
$script:GeoFail   = @{}
$script:GeoBudget = $RelayQueryLimit

function Test-PrivateIp {
    <#  内网 / 保留地址：查归属地没有意义，先剔掉。 #>
    param([string]$Ip)
    if ([string]::IsNullOrWhiteSpace($Ip)) { return $true }
    if ($Ip -match ':') { return $true }
    if ($Ip -match '^(10|127|0|255)\.') { return $true }
    if ($Ip -match '^169\.254\.') { return $true }
    if ($Ip -match '^192\.168\.') { return $true }
    if ($Ip -match '^172\.(1[6-9]|2[0-9]|3[01])\.') { return $true }
    if ($Ip -match '^100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.') { return $true }
    if ($Ip -match '^(22[4-9]|23[0-9]|24[0-9]|25[0-5])\.') { return $true }
    return $false
}

function Get-RelayPeer {
    <#  候选进程（加速器 + 常见游戏/平台）的 TCP 对端，已剔除内网。 #>
    $res  = New-Object System.Collections.ArrayList
    $seen = @{}
    # 先按 pid 把连接分好桶：原来是「每个候选进程都把整张连接表过滤一遍」（进程数 × 连接数），
    # 实测占 1.6 秒；改成一遍遍历建映射后，每个进程直接取自己那一桶。
    # 只是换了取数方式，筛选条件一个字没改 —— 结果与原来完全一致。
    $connByPid = @{}
    foreach ($c0 in @(Get-SnapTcp)) {
        $op0 = 0
        try { $op0 = [int]$c0.OwningProcess } catch { $op0 = 0 }
        if ($op0 -le 0) { continue }
        if (-not $connByPid.ContainsKey($op0)) { $connByPid[$op0] = New-Object System.Collections.ArrayList }
        [void]$connByPid[$op0].Add($c0)
    }
    foreach ($p in @(Get-SnapProcessList)) {
        $path = Get-ProcPath $p
        $isAccel = $false
        if (-not [string]::IsNullOrWhiteSpace($path)) {
            if ($path -match $AccelProcHints) { $isAccel = $true }
        }
        if (-not $isAccel -and ([string]$p.ProcessName -notmatch $RelayProcHints)) { continue }

        $mine = @()
        $pidKey = 0
        try { $pidKey = [int]$p.Id } catch { $pidKey = 0 }
        if ($pidKey -gt 0 -and $connByPid.ContainsKey($pidKey)) { $mine = @($connByPid[$pidKey]) }
        foreach ($c in $mine) {
            $ip = [string]$c.RemoteAddress
            if (Test-PrivateIp -Ip $ip) { continue }
            if ($seen.ContainsKey($ip)) { continue }
            $seen[$ip] = $true
            [void]$res.Add([pscustomobject]@{ Proc = [string]$p.ProcessName; IsAccel = $isAccel; Ip = $ip })
        }
    }
    return @($res)
}

function Get-GeoCacheMap {
    <#  读 加速器适配\_节点缓存.txt：一行  IP|国家|省|市|运营商|缓存时间。进程内只读一次。 #>
    if ($null -ne $script:GeoFile) { return $script:GeoFile }
    $map = @{}
    if (Test-Path $RelayCacheFile) {
        foreach ($ln in @([System.IO.File]::ReadAllLines($RelayCacheFile))) {
            $t = ([string]$ln).Trim()
            if ($t -eq '') { continue }
            $p = $t -split '\|'
            if ($p.Count -lt 6) { continue }
            $at = $null
            try { $at = [datetime]::ParseExact($p[5], 'yyyy-MM-dd HH:mm', $null) } catch { $at = $null }
            if ($null -eq $at) { continue }
            if (((Get-Date) - $at).TotalDays -gt 30) { continue }
            $map[$p[0]] = [pscustomobject]@{ Ip = $p[0]; Country = $p[1]; Region = $p[2]; City = $p[3]; Isp = $p[4] }
        }
    }
    $script:GeoFile = $map
    return $map
}

function Format-GeoPlace {
    <#  拼成短地名：香港·葵涌 / 中国·广州 / 中国。 #>
    param($Geo)
    if ($null -eq $Geo) { return '' }
    $c  = [string]$Geo.Country
    $r  = [string]$Geo.Region
    $ct = [string]$Geo.City
    # ip-api 的 zh-CN 有时返回繁体（中華人民共和國），跟别处的简体混在一起很难看，统一成简体
    $c = $c -replace '中華人民共和國|中華人民共和国', '中国'
    $tail = ''
    if ($ct) { $tail = $ct } elseif ($r) { $tail = $r }
    if ($c -and $tail) { return ('{0}·{1}' -f $c, $tail) }
    if ($c) { return $c }
    return ''
}

function Invoke-IpApiLookup {
    <#  用 curl.exe 在**本进程之外**取一次 JSON；取不到返回 $null。

        为什么不用 Invoke-RestMethod：2026-11-29 05:16:41 监控进程被 .NET Sockets 里的一次
        原生访问越界直接杀掉（Application 日志 .NET Runtime 1026，栈在
        System.Net.Sockets…SocketDelegateHelper.ConnectEx），PowerShell 层什么都抓不到 ——
        try/catch 对原生崩无效。这条 HTTP 查询是整个脚本里唯一会建 socket 的地方，
        挪到子进程里，崩也只崩子进程，监控还能继续跑。 #>
    param([string]$Url)

    $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
    if (-not (Test-Path -LiteralPath $curl)) { return $null }

    $tmp = [IO.Path]::Combine([IO.Path]::GetTempPath(), ('dsh-ipapi-' + [Guid]::NewGuid().ToString('N') + '.json'))
    try {
        # 不用管道接 stdout：管道会把 UTF-8 中文按控制台编码转一道，
        # 落文件再按 UTF-8 读，城市名才不会被转成乱码。
        $null = & $curl -s --max-time 6 -o $tmp $Url 2>$null
        if (-not (Test-Path -LiteralPath $tmp)) { return $null }
        $raw = [IO.File]::ReadAllText($tmp, $Utf8NoBom)
        if ([string]::IsNullOrWhiteSpace($raw)) { return $null }
        return ($raw | ConvertFrom-Json)
    } catch {
        return $null
    } finally {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    }
}

function Resolve-IpPlace {    <#  查归属地：内存 → 文件缓存 → 联网。返回 $null 表示「这次没查到」。 #>
    param([string]$Ip, [bool]$AllowQuery = $true)

    if ($script:GeoMem.ContainsKey($Ip)) { return $script:GeoMem[$Ip] }

    $cache = Get-GeoCacheMap
    if ($cache.ContainsKey($Ip)) {
        $script:GeoMem[$Ip] = $cache[$Ip]
        return $cache[$Ip]
    }

    if (-not $AllowQuery) { return $null }
    if ($script:GeoBudget -le 0) { return $null }

    # 刚失败过的 30 分钟内不再试，避免断网时每轮撞超时
    if ($script:GeoFail.ContainsKey($Ip)) {
        if (((Get-Date) - $script:GeoFail[$Ip]).TotalMinutes -lt 30) { return $null }
    }

    $script:GeoBudget--
    $geo = $null
    try {
        $url = 'http://ip-api.com/json/{0}?fields=status,country,regionName,city,isp&lang=zh-CN' -f $Ip
        $j = Invoke-IpApiLookup -Url $url
        if ($j -and ([string]$j.status -eq 'success')) {
            $geo = [pscustomobject]@{
                Ip = $Ip; Country = [string]$j.country; Region = [string]$j.regionName
                City = [string]$j.city; Isp = [string]$j.isp
            }
        }
    } catch { $geo = $null }

    if ($null -eq $geo) {
        $script:GeoFail[$Ip] = Get-Date
        return $null
    }

    $script:GeoMem[$Ip] = $geo
    if ($null -ne $script:GeoFile) { $script:GeoFile[$Ip] = $geo }
    try {
        $line = '{0}|{1}|{2}|{3}|{4}|{5}' -f $Ip, $geo.Country, $geo.Region, $geo.City, $geo.Isp, (Get-Date -Format 'yyyy-MM-dd HH:mm')
        [System.IO.File]::AppendAllText($RelayCacheFile, $line + "`r`n", $Utf8NoBom)
    } catch { $null = $_ }
    return $geo
}

function Get-RelayNode {
    <#  给候选对端查归属地。Foreign = 国家不是「中国」（港澳台算境外，正是跨境线路关心的那类）。
        一个游戏/加速器进程挂着境外 IP，基本就是中继。 #>
    $peers = @(Get-RelayPeer)
    if ($peers.Count -eq 0) { return @() }

    $script:GeoBudget = $RelayQueryLimit    # 每轮重置预算

    $res = New-Object System.Collections.ArrayList
    foreach ($pr in $peers) {
        $g       = Resolve-IpPlace -Ip $pr.Ip
        $place   = ''
        $foreign = $false
        if ($null -ne $g) {
            $place = Format-GeoPlace -Geo $g
            $c = [string]$g.Country
            if ($c -and ($c -ne '中国')) { $foreign = $true }
        }
        [void]$res.Add([pscustomobject]@{
            Ip      = $pr.Ip
            Proc    = $pr.Proc
            IsAccel = $pr.IsAccel
            Place   = $place
            Foreign = $foreign
        })
    }
    return @($res)
}
function Get-AccelAbroadPeer {
    <#  连接型判据（额外层，只在日志层认不出时用）：
        看加速器进程有没有连着境外地址。国内连接一律不算 —— UU 空闲时只连国内边控，
        真正加速时才会连香港中继（如 103.28.54.x，属 Valve 香港中继段）。
        返回 Hit/Ip/Place/Count；查不到归属地时不判命中（宁可不说，也不瞎说）。 #>
    param([object[]]$Procs)

    $res = [pscustomobject]@{ Hit = $false; Ip = ''; Place = ''; Count = 0 }

    $ids = @()
    foreach ($p in @($Procs)) {
        if ($p -and $p.Id) { $ids += [int]$p.Id }
    }
    if ($ids.Count -eq 0) {
        $ids = @(Get-AccelProcess | ForEach-Object { [int]$_.Id })
    }
    if ($ids.Count -eq 0) { return $res }

    $priv = '^(10\.|127\.|169\.254\.|192\.168\.|172\.(1[6-9]|2[0-9]|3[01])\.|100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.|0\.0\.0\.0$|169\.|224\.|239\.|::|fe80|fc|fd)'
    $ips = @(Get-SnapTcp |
        Where-Object { [string]$_.State -eq 'Established' -and ($ids -contains [int]$_.OwningProcess) } |
        ForEach-Object { [string]$_.RemoteAddress } |
        Where-Object { $_ -and ($_ -notmatch $priv) } |
        Sort-Object -Unique)
    if ($ips.Count -eq 0) { return $res }

    $res.Count = $ips.Count
    $asked = 0
    foreach ($ip in $ips) {
        $allow = ($asked -lt 3)
        $place = Resolve-IpPlace -Ip $ip -AllowQuery $allow
        if ($allow) { $asked++ }
        if ($place -and ($place -notmatch '^中国')) {
            $res.Hit = $true; $res.Ip = $ip; $res.Place = $place
            return $res
        }
    }
    return $res
}
function Get-AccelState {
    <#  合成加速器状态：通用信号 + 适配器增强 + 兜底。
        返回的 Label 直接写进 CSV 的「加速状态」列。 #>
    $sig      = Get-VpnSignal
    $adapters = @(Get-AccelAdapterList)
    $wfp      = Get-WfpAccelSignal

    $vendor = ''; $vmode = ''; $game = ''; $region = ''
    $node = ''; $server = ''; $egress = ''; $logPath = ''
    $logPath2 = ''
    $notes = @()

    $adapterQuiet = ''
    $whenProcSeen = ''   # whenproc 命中的辅助进程名（留作证据文案用）
    $whenProcCfg  = ''   # 配了 whenproc 的辅助进程名（不管此刻有没有命中）

    # 日志停更（由 ini 的 stale=<分钟> 控制）：加速器异常断开时常常不写停止行，
    # 光看最后一条「加速成功」会永远卡在「加速中」。停更超过 stale 分钟就不敢下结论。
    $staleName = ''; $staleAge = 0; $staleLim = 0
    foreach ($ad in $adapters) {
        # 客户端进程都不在 = 不可能正在加速。
        # 不加这一条，关掉加速器后日志里最后一条「加速成功」会让状态永远停在「加速中」。
        if ($ad.process) {
            $alive = $false
            foreach ($pn in (@([string]$ad.process) -split '\|')) {
                $nm = [System.IO.Path]::GetFileNameWithoutExtension($pn.Trim())
                if ([string]::IsNullOrWhiteSpace($nm)) { continue }
                if (@(Get-SnapProcessList | Where-Object { $_.ProcessName -eq $nm }).Count -gt 0) { $alive = $true; break }
            }
            if (-not $alive) { continue }
        }

        # ── 辅助进程判据（可选）──────────────────────────────────────────────
        # UU 这类「进程内代理」不建隧道网卡、日志是 hex 密文、本地接口要鉴权，
        # 但它加速时会拉起一个只在加速期间存在的辅助进程（UU 是 uu_neths_helper.exe）。
        # ini 里写 whenproc=<进程名正则> 就能判，退出即消失（2026-11-28 实测 2 秒内复现）。
        # 只在「没有隧道网卡强信号」时生效 —— 路由模式要显示成「加速中·路由模式」，不能被盖掉。
        if ($ad.whenproc -and $sig.Level -ne 'strong') {
            $whenProcCfg = [string]$ad.whenproc
            $hitHelper = @()
            foreach ($wn in (@([string]$ad.whenproc) -split '\|')) {
                $wnm = [System.IO.Path]::GetFileNameWithoutExtension($wn.Trim())
                if ([string]::IsNullOrWhiteSpace($wnm)) { continue }
                $hitHelper += @(Get-SnapProcessList | Where-Object { $_.ProcessName -eq $wnm })
            }
            if ($hitHelper.Count -gt 0) {
                $vendor       = [string]$ad.name
                $whenProcSeen = ('{0}(PID {1})' -f $hitHelper[0].ProcessName, $hitHelper[0].Id)
                if (-not $ad.logpath -and -not $ad.logname) { continue }
            } elseif (-not $ad.logpath -and -not $ad.logname) {
                # 配了 whenproc 却没配日志：辅助进程不在 = 可以确定此刻没在加速
                if ($adapterQuiet) { $adapterQuiet = $adapterQuiet + '、' + [string]$ad.name } else { $adapterQuiet = [string]$ad.name }
                continue
            }
        }

        $p = Resolve-AccelLogPath -Adapter $ad
        if ([string]::IsNullOrWhiteSpace($p)) { continue }
        $s = Read-AccelLogState -Adapter $ad -Path $p

        # ── 第二日志（可选）：只用来补主日志没给的字段 ──
        $p2 = ''
        if ($ad.logpath2 -or $ad.logname2) {
            $p2 = Resolve-AccelLogPath -Adapter $ad -Which 2
            if (-not [string]::IsNullOrWhiteSpace($p2)) {
                $t2 = Get-LogTailText -Path $p2 -MaxBytes 262144
                if ($t2) {
                    $ev2 = @(($t2 -split [char]10) | Where-Object { $_.Trim() })
                    for ($j2 = $ev2.Count - 1; $j2 -ge 0; $j2--) {
                        $x2 = [string]$ev2[$j2]
                        if (-not $s.Node     -and $ad.node   -and $x2 -match [string]$ad.node)   { $s.Node   = $Matches[1].Trim() }
                        if (-not $s.Server   -and $ad.server -and $x2 -match [string]$ad.server) { $s.Server = $Matches[1].Trim() }
                        if (-not $s.EgressIp -and $ad.egress -and $x2 -match [string]$ad.egress) { $s.EgressIp = $Matches[1].Trim() }
                        if (-not $s.Game     -and $ad.game   -and $x2 -match [string]$ad.game)   { $s.Game   = $Matches[1].Trim() }
                        if (-not $s.Region   -and $ad.region -and $x2 -match [string]$ad.region) { $s.Region = $Matches[1].Trim() }
                        if (-not $s.Mode     -and $ad.mode   -and $x2 -match [string]$ad.mode)   { $s.Mode   = $Matches[1].Trim() }
                        if ($s.Node -and $s.Server -and $s.EgressIp -and $s.Game -and $s.Region -and $s.Mode) { break }
                    }
                }
            }
        }

        # ── 停更判定：日志很久没动静 → 不敢说是「加速中」（ini 里 stale=<分钟>）──
        if ($ad.stale -and $s.Connected) {
            $lim = 0
            if ([int]::TryParse([string]$ad.stale, [ref]$lim) -and $lim -gt 0) {
                try {
                    $age = ((Get-Date) - (Get-Item -LiteralPath $p).LastWriteTime).TotalMinutes
                    if ($age -gt $lim) {
                        $s.Connected = $false
                        $staleName = [string]$ad.name
                        $staleAge = [int]$age
                        $staleLim = $lim
                    }
                } catch { $null = $_ }
            }
        }

        if ($staleName) {
            # 厂商是认出来了，只是不敢断定此刻在加速 —— 记下厂商和日志路径给探测页用，不再看下一家
            $vendor  = [string]$ad.name
            $logPath = $p
            if ($p2) { $logPath2 = $p2 }
            break
        }
        if ((-not $s.Connected) -and $ad.process -and -not $staleName) {
            # 客户端在跑、日志也读到了，但最后一条是「已停止」→ 此刻就是没加速。
            # 记下来，别让后面的 WFP / 隧道证据把它兜成「已运行」——
            # 2026-11-27 有 55 行被这么错标过（雷神 13:55–14:30 明明没在加速）。
            if ($adapterQuiet) { $adapterQuiet = $adapterQuiet + '、' + [string]$ad.name } else { $adapterQuiet = [string]$ad.name }
            if ($s.Note) { $notes += [string]$s.Note }   # 顺手把「为什么用不了」带上（例如内核服务没装上）
            continue
        }
        if ($s.Connected) {
            $vendor  = [string]$ad.name
            $vmode   = [string]$s.Mode
            $game    = [string]$s.Game
            $region  = [string]$s.Region
            $node    = [string]$s.Node
            $server  = [string]$s.Server
            $egress  = [string]$s.EgressIp
            $logPath = $p
            if ($p2) { $logPath2 = $p2 }
            if ($s.Note) { $notes += [string]$s.Note }
            break
        }
    }

    $discovered = @()
    if (-not $vendor -and -not $adapterQuiet) {
        $discovered = @(Get-AccelDiscoveredLog)
        if ($discovered.Count -gt 0) {
            $logPath = [string]$discovered[0].Path
            $notes += ('自动找到了 {0} 的日志（{1}），但还没有它的适配器 —— 认不出加速状态、游戏名和节点' -f $discovered[0].Proc, [System.IO.Path]::GetFileName([string]$discovered[0].Path))
        }
    }

    $connected = $false
    $label     = '未加速'

    if ($vendor -and -not $staleName) {
        # 适配器日志明确说在加速 —— 这条比网卡证据更直接
        $connected = $true
        if ($vmode) { $label = ('加速中·{0}·{1}' -f $vendor, $vmode) } else { $label = ('加速中·{0}' -f $vendor) }
        if ($whenProcSeen) {
            $notes += ('依据是它的辅助进程 {0} 正在跑 —— 这类加速器不建隧道网卡、日志又加密，进程存在与否是系统层唯一可靠的信号' -f $whenProcSeen)
        } elseif ($sig.Level -eq 'none') {
            $notes += '日志显示在加速，但网卡上看不到隧道 —— 多数进程模式就这样，只接管指定游戏的进程，脚本自己的包不进隧道'
        }
    } elseif ($sig.ReverseProxy) {
        # 反代型：只把域名指向本机再本地反代，不动路由、不动网卡
        $connected = $true
        $label = '反代型加速'
        $notes += '这类工具只改域名指向 + 本机反代，不改 IP 路由 —— 本报告的延迟/丢包与没开它时一样，别和隧道型加速器横着比'
    } elseif ($sig.Level -eq 'strong') {
        $connected = $true
        if ($sig.VpnTunnel) {
            # VPN / 组网工具（ZeroTier、Tailscale、WireGuard 一类）也会建隧道网卡、也改路由。
            # 它确实在接管流量，但**不是游戏加速器** —— 说成「加速中·路由模式」会被当成给游戏提速了（v11.3）。
            $vpnNic = (@($sig.Adapters | Where-Object { $_.Vpn -eq $true } | ForEach-Object { $_.Name }) -join '、')
            $label = '疑似 VPN 隧道'
            $notes += ('看到 VPN 隧道网卡在承载流量（{0}）—— 这是 VPN / 组网工具，不是游戏加速器；它的延迟与丢包不代表游戏那一跳' -f $vpnNic)
        } else {
            $label = '加速中'
            $notes += '看到隧道迹象，但没有可用的加速器日志 —— 认不出是哪家，也拿不到节点名'
        }
    } elseif ($staleName) {
        # 客户端在跑、但日志已经停更很久 → 既不能说在加速，也不能说没加速。
        $label = ('不确定·{0}日志停更' -f $staleName)
        $notes += ('{0} 的日志最后更新是 {1} 分钟前，超过 {2} 分钟没动静 —— 它异常断开时不写停止行，所以判断不了此刻有没有在加速' -f $staleName, $staleAge, $staleLim)
    } elseif ($adapterQuiet) {
        # 适配器认出了厂商、客户端也在跑，但日志说已停止 → 没加速。
        # 放在 WFP 之前：真看到隧道/反代证据时以证据为准，看不到才用这条。
        $label = ('未加速·{0}在跑' -f $adapterQuiet)
        if ($whenProcCfg) {
            $notes += ('{0} 的客户端在跑，但它的辅助进程 {1} 没在跑 —— 所以此刻没在加速' -f $adapterQuiet, $whenProcCfg)
        } else {
            $notes += ('{0} 的客户端在跑，但日志里最后一条状态不是「加速中」，所以此刻没在加速' -f $adapterQuiet)
        }
    } elseif ($wfp.Running) {
        # WFP 型：客户端活着、驱动在跑，但不建网卡也不改路由 —— 脚本看不出此刻是否真在加速
          # 连接型判据（额外层，以日志层为主）：日志读不出来时，看它有没有连境外地址
          $abroad = Get-AccelAbroadPeer -Procs $wfp.Procs
          # 在跑的 WFP 驱动必须属于「同一个厂商」，才能拿它当证据。
          # 这台机器上常年挂着 6 个加速器的驱动（net_filter / glaccwfp / nfwfp / xlaccwfp …），
          # 随便哪家开着都能凑成「驱动在跑 + 有个客户端在跑」，把它当成「这个客户端在加速」就是张冠李戴。
          # 2026-11-29 实测：逍遥加速器只是打开、没点加速，脚本却报「加速中·进程模式」。
          $sameVendor = ($wfp.Vendor -and $wfp.Vendor -ne '某个加速器')
          if ($sameVendor -and $abroad.Hit) {
              $connected = $true
              $label = '加速中·WFP型（按连接判断）'
              $notes += ('{0} 的 WFP 驱动在跑（{1}）；日志读不出，但它此刻连着外网地址 {2}（{3}）—— 这条结论是按连接推断的，不是日志里写的' -f $wfp.Vendor, ($wfp.Drivers -join '、'), $abroad.Ip, $abroad.Place)
          } elseif ($sameVendor) {
              $label = '已运行·WFP型'
              $notes += ('检测到 {0} 的 WFP 驱动在跑（{1}）—— 这类加速器按进程过滤流量，不建网卡也不改路由，日志也读不出；它当前的对外连接都是国内的，看不出此刻是否在加速' -f $wfp.Vendor, ($wfp.Drivers -join '、'))
          } else {
              $label = '已运行·WFP型'
              $notes += ('客户端在跑，但此刻看不出是否在加速：在跑的 WFP 驱动（{1}）属于**别家**，不能拿来当这一家的证据；而且它的日志还读不出来' -f $wfp.Vendor, ($wfp.Drivers -join '、'))
          }    } elseif ($sig.Level -eq 'weak') {
        $label = '不确定'
        $notes += '有疑似接管的迹象，但证据不足，不敢断定'
    }

    # 判断「脚本自己的包到底走哪」：不能看「有没有隧道路由」，要看实测这个目标的出网接口。
    # 2026-11-27 在 UU 上实测到：它开了「路由模式」，加了 24 条 Steam 网段的路由，
    # 但默认路由仍在 WLAN，而脚本查 IP 用的是 223.5.5.5，不在那 24 条里 ——
    # 于是包走直连，出口 IP 还是家里的，但「隧道路由数 > 0」会让旧逻辑说成「包也进隧道」。
    # 「隧道存在」和「脚本的包进了隧道」是两件事，混着说就是假话。
    $tunIdx = -1
    foreach ($h in @($sig.Adapters)) {
        if ($null -ne $h.ifIndex) { $tunIdx = [int]$h.ifIndex; break }
    }

    $probeIdx = -1
    if ($script:TargetIp) {
        try {
            $fr = @(Find-NetRoute -RemoteIPAddress $script:TargetIp -ErrorAction SilentlyContinue)
            if ($fr.Count -gt 0) { $probeIdx = [int]$fr[0].InterfaceIndex }
        } catch { $null = $_ }
    }

    $probeName = ''
    if ($probeIdx -ge 0) {
        $tmpAd = @(Get-NetAdapter -IncludeHidden -ErrorAction SilentlyContinue | Where-Object { [int]$_.ifIndex -eq $probeIdx } | Select-Object -First 1)
        if ($tmpAd.Count -gt 0) { $probeName = [string]$tmpAd[0].Name }
    }

    $via = '直连（没看到隧道）'
    if ($tunIdx -ge 0) {
        if ($probeIdx -eq $tunIdx) {
            $via = '加速隧道（脚本的包也进了隧道，测的就是加速后的链路）'
        } else {
            $via = ('直连到 {0}（走 {1}）—— 隧道只接管了部分目的地，脚本的包没进去' -f $script:TargetIp, $probeName)
        }
    }

    $routeCnt = 0
    foreach ($h in @($sig.Adapters)) { $routeCnt += [int]$h.Routes }

    # 推断节点：本机看不到出口 IP，但看得到「这些进程连着哪」。
    # 全解析出来的境外地名才写；有没查到的就不下结论（宁可空着也不瞎写「境内」）。
    $relayAll  = @(Get-RelayNode)
    # 2026-11-28：只把「游戏 / 平台进程」的对端记成节点。
    # 加速器自己也在挂一堆 TCP（控制通道 1883/MQTT、登录、埋点、CDN），它们同样是"对外连接"，
    # 但不是你的游戏在走的中继。不区分的话两天能攒出 154 个"节点"，真正的中继只有三五个。
    $relay     = @($relayAll | Where-Object { -not $_.IsAccel })
    # 顺手把 IP 也留一份：归属地要联网查才准，但 IP 本身是本机看到的原始事实，
    # 可能想自己拿去查（ipip.net / ipinfo.io / 问加速器客服），所以 CSV 里单独存一列。
    $relayIp   = (@($relay | ForEach-Object { [string]$_.Ip } | Select-Object -Unique) -join '、')
    $relayText = ''
    if ($relay.Count -gt 0) {
        $frg = @($relay | Where-Object { $_.Foreign })
        $unk = @($relay | Where-Object { -not $_.Place })
        if ($frg.Count -gt 0) {
            $relayText = (@($frg | ForEach-Object { $_.Place } | Select-Object -Unique) -join '、')
        } elseif ($unk.Count -eq 0) {
            $relayText = '境内'
        }
    }
    # 逐 IP 的归属地映射（ip=归属地；多个用「；」分隔）。
    # 只有它才能让报告在「不联网」的情况下把每个中继 IP 对应到当时的归属地：
    # $relayText 只是汇总（境外地名 或「境内」），一格写不下多个 IP 各自的归属。
    $relayMap = ''
    if ($relay.Count -gt 0) {
        $relayMap = (@($relay | ForEach-Object {
                    $pp = [string]$_.Place
                    if (-not $pp) { $pp = '未查到' }
                    ('{0}={1}' -f [string]$_.Ip, $pp)
                }) -join '；')
    }

    # 逐 IP 的进程映射（ip=进程名；多个用「；」分隔）。报告靠它标出每个中继是哪个进程在连。
    $relayProc = ''
    if ($relay.Count -gt 0) {
        $relayProc = (@($relay | ForEach-Object {
                    ('{0}={1}' -f [string]$_.Ip, [string]$_.Proc)
                }) -join '；')
    }

    # 「怎么接管的」（进程 / 路由 / 反代）由信号判定，和厂商自己说的那个「模式」是两件事：
    # 厂商的「模式四」可能只是它的转发算法名，不代表它建没建隧道。
    # 显示顺序按用户要求：先写是进程还是路由，再写厂商给的模式 —— 例「加速中·雷神·路由模式·模式四」。
    $transport = ''
    if ($sig.ReverseProxy)           { $transport = '反代型' }
    elseif ($sig.Level -eq 'strong') { $transport = '路由模式' }
    # 用「辅助进程判据」认出来的适配器，本来就是因为「它不建隧道」才走这条路（日志不可读、网卡无痕），
    # 所以它的接管方式可以直接定成进程模式；不能靠「反正机器上有某个 WFP 驱动在跑」去倒推 ——
    # 这台机器常年挂着 6 家加速器的驱动，那样推出来的「进程模式」是蒙对的，不是判出来的。
    elseif ($whenProcSeen)          { $transport = '进程模式' }
    elseif ($wfp.Running)            { $transport = '进程模式' }

    if ($label -like '加速中*') {
        $parts = @('加速中')
        if ($vendor)    { $parts += [string]$vendor }
        if ($transport) { $parts += $transport }
        if ($vmode -and ([string]$vmode -ne $transport)) { $parts += [string]$vmode }

        $label = ($parts -join '·')
    }

    return [pscustomobject]@{
        Connected = $connected
        Label     = $label
        WhenProc  = $whenProcSeen
        Vendor    = $vendor
        Mode      = $vmode
        Game      = $game
        Region    = $region
        Node      = $node
        Server    = $server
        EgressIp  = $egress
        RouteCnt  = $routeCnt
        ProbeVia  = $via
        LogPath   = $logPath
        LogPath2  = $logPath2
        Discovered = $discovered
        Signals   = $sig
        Relay     = $relay
        RelayAll  = $relayAll
        RelayIp   = $relayIp
        RelayText = $relayText
        RelayMap  = $relayMap
        RelayProc = $relayProc
        Note      = ($notes -join '；')
    }
}

function Get-AccelRoster {
    <#  逐家列出「此刻在场的加速器」，一家一行，互不覆盖（v11.4）。

        以前只有一个总状态：多家同时开着时，后判出来的会把前面的盖掉 ——
        2026-11-29 冬月同时开 CC / TM / 古怪 / UU 四家 + ZeroTier，
        脚本只显示了 ZeroTier 那一条，其余四家一个都没露头。

        这里不做全局推断，只逐家回答两件事：它的进程在不在、它自己的日志说什么。
        读不出日志的（UU / 逍遥这类加密或无日志的）如实写「状态未知」，不猜。
    #>
    $rows  = New-Object System.Collections.ArrayList
    $procs = @(Get-SnapProcessList)

    foreach ($ad in @(Get-AccelAdapterList)) {
        # ini 里写的是「XianNiu.exe」这种文件名，而 Get-Process 的 ProcessName 没有扩展名 ——
        # 直接比会永远不相等（v11.4 第一版就栽在这，表里一家都没出来）。
        # ini 的 process 可能写成「GuGuai.exe|gglauncher.exe|guguaiwebhelper.exe」这种竖线分隔的多个名字，
        # 而且写的是带扩展名的文件名，而 Get-Process 的 ProcessName 没有扩展名 —— 两边都要处理：
        # 只处理一边就会出现「整家漏掉」或「永远不相等」（v11.4 前两版分别栽在这两件事上）。
        $pnList = @(([string]$ad.process) -split '\|' |
                    ForEach-Object { [System.IO.Path]::GetFileNameWithoutExtension($_.Trim()) } |
                    Where-Object { $_ -ne '' })
        $wpList = @(([string]$ad.whenproc) -split '\|' |
                    ForEach-Object { [System.IO.Path]::GetFileNameWithoutExtension($_.Trim()) } |
                    Where-Object { $_ -ne '' })

        $run = @()
        if ($pnList.Count -gt 0) { $run  = @($procs | Where-Object { $pnList -contains $_.ProcessName }) }
        $wRun = @()
        if ($wpList.Count -gt 0) { $wRun = @($procs | Where-Object { $wpList -contains $_.ProcessName }) }
        $wok = ($wRun.Count -gt 0)
        if ($run.Count -eq 0 -and -not $wok) { continue }

        $hasRule = (([string]$ad.logname) -ne '') -or (([string]$ad.logpath) -ne '')
        $st      = $null
        if ($hasRule) {
            $lp = (Resolve-AccelLogPath -Adapter $ad)
            if ($lp) { $st = Read-AccelLogState -Adapter $ad -Path $lp }
        }

        if ($wok) {
            $state = '加速中'
            $why   = ('辅助进程 {0} 在跑' -f ([string]$wRun[0].ProcessName))
        } elseif ($wpList.Count -gt 0 -and -not $hasRule) {
            # 这类只认「辅助进程」一个信号（UU / 逍遥）：辅助进程不在 = 没在加速。
            # 不能说成「未适配日志」—— 适配规则是有的，只是它本来就不写日志。
            $state = '已运行·未加速'
            $why   = ('辅助进程 {0} 没在跑（这家没有可读日志，只认这个信号）' -f ($wpList -join ' / '))
        } elseif ($st -and $st.Note) {
            $state = '已运行·状态未知'
            $why   = [string]$st.Note
        } elseif ($st -and $st.Connected) {
            $state = '加速中'
            $why   = '它的日志里最后一条是「加速成功」'
        } elseif ($st) {
            $state = '已运行·未加速'
            $why   = '它的日志里最后一条是停止'
        } else {
            $state = '已运行·未适配日志'
            $why   = '日志读不出来（没有适配规则，或文件不在）'
        }

        $extra = @()
        if ($st) {
            if ($st.Game)   { $extra += ('游戏 ' + [string]$st.Game) }
            if ($st.Region) { $extra += ('区服 ' + [string]$st.Region) }
            if ($st.Node)   { $extra += ('节点 ' + [string]$st.Node) }
            if ($st.Mode)   { $extra += ('模式 ' + [string]$st.Mode) }
        }
        if ($extra.Count -gt 0) { $why = $why + '；' + ($extra -join '；') }

        # 这几个字段是给 [3]「多家同时加速」逐家明细用的：Why 里是人读的一句话，
        # 而 [3] 要按「游戏 / 节点 / 服务器 / 出口」分字段排，所以原文也一并带出来。
        [void]$rows.Add([pscustomobject]@{
            Vendor = [string]$ad.name
            Type   = '加速器'
            State  = $state
            Why    = $why
            Game   = if ($st) { [string]$st.Game }     else { '' }
            Region = if ($st) { [string]$st.Region }   else { '' }
            Node   = if ($st) { [string]$st.Node }     else { '' }
            Server = if ($st) { [string]$st.Server }   else { '' }
            Egress = if ($st) { [string]$st.EgressIp } else { '' }
            Mode   = if ($st) { [string]$st.Mode }     else { '' }
        })
    }
    return @($rows)
}

function Write-AccelRoster {
    <#  把 Get-AccelRoster 的结果（可再并上 VPN 进程行）打成一张表。 #>
    param($Rows, $ExtraRows = @())

    $all = New-Object System.Collections.ArrayList
    foreach ($r in @($Rows))     { if ($r) { [void]$all.Add($r) } }
    foreach ($r in @($ExtraRows)) { if ($r) { [void]$all.Add($r) } }
    if ($all.Count -eq 0) { return }

    $rows  = @()
    $color = @()
    foreach ($r in $all) {
        $rows += ,@([string]$r.Vendor, [string]$r.Type, [string]$r.State, [string]$r.Why)
        $c = 'Gray'
        if ([string]$r.State -like '加速中*') { $c = 'Green' }
        elseif ([string]$r.State -like '*未知*') { $c = 'DarkYellow' }
        elseif ([string]$r.State -like '*未加速*') { $c = 'Yellow' }
        $color += $c
    }
    # Write-Table 的 -Align 必须给：不给的话 $Align 是 $null，$Align[$i] 取到空、整张表渲染成空白行
    Write-Table -Header @('厂商', '类型', '此刻状态', '依据 / 细节') -Align @('Left', 'Left', 'Left', 'Left') -Rows $rows -RowColors $color -Indent 2
}

function Get-TunnelTraffic {
    <#  隧道建好了 ≠ 流量在里面。
        隧道型加速器是按目标分流的：只有目的地落在分流路由里的连接，才会用隧道网卡的地址发起。
        所以「本地地址 = 隧道网卡 IP」的那批连接，就是正在被加速的流量的铁证；
        一条都没有，就说明隧道空转（游戏没开 / 还没开始加速 / 只接管了没在用的服务）。 #>
    $sig2 = Get-VpnSignal
    if (@($sig2.Adapters).Count -eq 0) { return $null }

    $tunNames = @()
    $tunAddrs = @()
    foreach ($h in @($sig2.Adapters)) {
        $tunNames += [string]$h.Name
        foreach ($ip in @(Get-NetIPAddress -InterfaceIndex ([int]$h.ifIndex) -AddressFamily IPv4 -ErrorAction SilentlyContinue)) {
            if ($ip.IPAddress) { $tunAddrs += [string]$ip.IPAddress }
        }
    }
    if ($tunAddrs.Count -eq 0) {
        return [pscustomobject]@{ Names = $tunNames; Addrs = @(); Total = 0; Rows = @() }
    }

    # 两点讲究：
    # (1) 隧道内部的点对点对端（172.19.84.238 这类）要剔掉 —— 那是加速器自己在隧道里的内部通道，
    #     不是「被加速的流量」，留着只会让表变长、还查不到归属地。
    # (2) 同一条连接会有多条（比如 Steam 对同一个 CDN 开 3 个连接），要按「进程＋对端」合并成一行并计数，
    #     否则表里全是重复行。
    $agg = @{}
    foreach ($c2 in @(Get-SnapTcp | Where-Object { [string]$_.State -eq 'Established' })) {
        if ($tunAddrs -notcontains [string]$c2.LocalAddress) { continue }
        $rip = [string]$c2.RemoteAddress
        if (Test-PrivateIp -Ip $rip) { continue }
        $pn = ('PID {0}' -f $c2.OwningProcess)
        $pp2 = $null
        try { $pp2 = Get-SnapProcessList | Where-Object { [int]$_.Id -eq [int]$c2.OwningProcess } | Select-Object -First 1 } catch { $pp2 = $null }
        if ($pp2) { $pn = [string]$pp2.ProcessName }
        $key = ('{0}|{1}|{2}' -f $pn, $rip, [int]$c2.RemotePort)
        if ($agg.ContainsKey($key)) { $agg[$key].N = [int]$agg[$key].N + 1 }
        else { $agg[$key] = [pscustomobject]@{ Proc = $pn; Remote = $rip; Port = [int]$c2.RemotePort; N = 1 } }
    }
    $rows = @($agg.Values | Sort-Object Proc, Remote)

    $sum = 0
    foreach ($r2 in $rows) { $sum += [int]$r2.N }

    return [pscustomobject]@{ Names = $tunNames; Addrs = $tunAddrs; Total = $sum; Rows = $rows }
}

function Show-AccelProbe {
    <#  [6] 探测加速器：把脚本能看到的所有证据摊开，认不出来的部分由人来补。 #>
    Write-Host ''
    Write-C '── 加速器探测 ──' 'Cyan'

    $sig = Get-VpnSignal
    $acc = Get-AccelState
    $labelColor = switch -Wildcard ($acc.Label) {
        '加速中*' { 'Green' }
        '不确定'  { 'Yellow' }
        default   { 'Gray' }
    }
    $layer1 = switch ($sig.Level) {
        'strong' { '网卡/路由层看到接管（strong）' }
        'weak'   { '网卡/路由层只有弱迹象（weak）' }
        default  { '网卡/路由层没看到接管' }
    }
    $modeText = ''
    if ($acc.Mode) { $modeText = '（' + $acc.Mode + '）' }
    if ($acc.Vendor) {
        $layer2 = '日志适配层认出 ' + $acc.Vendor + $modeText
    } elseif ($acc.Label -match '^未加速·(.+?)在跑$') {
        $layer2 = ('日志适配层认出「' + $Matches[1] + '」，但它日志里最后一条是空闲 —— 此刻没在加速')
    } else {
        $layer2 = '日志适配层没认出厂商'
    }
    # ── 多家同时加速时，「结论」只写一家会让人以为另一家没被认出来 ──
    # 2026-11-29 冬月同时点了古怪 + UU：下面那张逐家表两家都在，
    # 可「结论」还写着「加速中·古怪…」，看着就像 UU 没被识别。结论要按家列全。
    $roster = @(Get-AccelRoster)
    $accOn  = @($roster | Where-Object { [string]$_.State -eq '加速中' })
    $concl  = $acc.Label
    if ($accOn.Count -ge 2) {
        $concl = ('加速中·{0}（{1} 家同时在加速）' -f (($accOn | ForEach-Object { [string]$_.Vendor }) -join '、'), $accOn.Count)
        $labelColor = 'Green'
    }
    Write-C ('  结论     : {0}' -f $concl) $labelColor
    if ($accOn.Count -ge 2) {
        $firstOne = $true
        foreach ($ao in $accOn) {
            # roster 的 Why 前半句是「为什么算在加速」，后半句是游戏 / 区服 / 节点 / 模式，
            # 前半句这里用不上（结论那行已经说了），只留后半句的明细。
            $det = [string]$ao.Why
            $det = $det -replace '^它的日志里最后一条是「加速成功」；?', ''
            $det = $det -replace '^辅助进程 .+? 在跑；?', ''
            if ([string]::IsNullOrWhiteSpace($det)) {
                # 走到这里说明「为什么算在加速」那一句已经被剥掉了：可能是日志法、也可能是辅助进程法。
                # 辅助进程那类（UU / 逍遥）本来就没有可读日志，说「日志说」是错的。
                if ([string]$ao.Why -match '^辅助进程') {
                    $det = '辅助进程在跑（这家没有可读日志，只能判到这一步）'
                } else {
                    $det = '它的日志说在加速，但没写出游戏 / 节点'
                }
            }
            $tag = if ($firstOne) { '  同时加速 : ' } else { '             ' }
            Write-C ('{0}{1} —— {2}' -f $tag, [string]$ao.Vendor, $det) 'Green'
            $firstOne = $false
        }
    }
    Write-C ('  第一层   : {0}' -f $layer1) 'Gray'
    # 辅助进程判据命中的时候，第二层其实不是「日志」认出来的，措辞要改，不然自相矛盾
    if ($acc.WhenProc) { $layer2 = ('辅助进程判据认出 {0}' -f $acc.Vendor) }
    if ($accOn.Count -ge 2) {
        $layer2 = ('逐家认出 {0}' -f (($accOn | ForEach-Object { [string]$_.Vendor }) -join '、'))
    }
    Write-C ('  第二层   : {0}' -f $layer2) 'Gray'
    $layer3 = '没看到 hosts 劫持 / 本机反代'
    if ($sig.ReverseProxy) {
        $layer3 = ('{0}，hosts 指向本机 {1} 条' -f $sig.EdgeText, [int]$sig.HostsCount)
    } elseif ([int]$sig.HostsCount -ge 3) {
        $layer3 = ('hosts 里有 {0} 条域名指向本机，但没进程在反代（可能退出时没还原）' -f [int]$sig.HostsCount)
    }
    Write-C ('  第三层   : {0}' -f $layer3) 'Gray'
    if ($acc.LogPath -and $acc.Vendor) { Write-C ('  日志     : {0}' -f $acc.LogPath) 'DarkGray' }
    if ($acc.LogPath2) { Write-C ('  日志2    : {0}' -f $acc.LogPath2) 'DarkGray' }
    # 证据：第三层已经原样说过的那条不再重复；只有一条就接在冒号后面，多条才列表
    $evs = @($sig.Evidence)
    if ($sig.ReverseProxy) {
        $evs = @($evs | Where-Object { $_ -notmatch '^本地 \d+ 端口反代' })
    }
    if ($evs.Count -eq 1) {
        Write-C ('  证据     : {0}' -f $evs[0]) 'Gray'
    } elseif ($evs.Count -gt 1) {
        Write-C ('  证据     :') 'Gray'
        foreach ($e in $evs) { Write-C ('      · {0}' -f $e) 'Gray' }
    }
    if ($sig.Level -eq 'none' -and $acc.Vendor) {
        Write-C '                （进程模式不建隧道网卡，网卡层看不到是正常的）' 'DarkGray'
    }
    # [6] 以前只印状态不印注；注里往往正是「为什么用不了」的原因（内核服务没装、日志已停止…）。
    if ($acc.Note) {
        # 多家同时加速时，这句注是「主判定那一家」的口径，直接原样印会和上面的结论打架
        # （2026-11-29：古怪+UU 同时加速，结论写着两家在加速、注里却说「此刻没在加速」）。
        if ($accOn.Count -ge 2) {
            Write-C ('  说明     : （以下是「主判定」那一家的口径，多家同时开时以「同时加速」那几行为准）') 'DarkGray'
            Write-C ('             {0}' -f $acc.Note) 'DarkGray'
        } else {
            Write-C ('  说明     : {0}' -f $acc.Note) 'DarkGray'
        }
    }

    # ── 能力边界 ──
    # 这一节是给「看报告的人」看的，不是给脚本用的：
    # 读到「未加速 / 没有节点 / 出口 IP 空着」时，最容易误判成自己没配对或者脚本坏了。
    # 所以这里按它实际的接管方式，把「为什么拿不到」一条条写出来 —— 机制是真的，不是敷衍。
    $wfpB  = Get-WfpAccelSignal
    $discB = @($acc.Discovered)
    $encN  = 0
    foreach ($d in $discB) {
        try {
            $tailB = Get-LogTailText -Path ([string]$d.Path) -MaxBytes 4096
            if (Test-LogLooksEncrypted -Text $tailB) { $encN++ }
        } catch { $null = $_ }
    }

    Write-Host ''
    Write-C '  ── 能力边界：这类加速器能测什么、测不到什么 ──' 'Cyan'

    if ($acc.Label -match '^未加速·.+在跑$') {
        Write-C '      · 客户端开着，但这会儿没在加速 —— 所以没有「接管方式」可说。' 'Gray'
        Write-C '      · 点一次加速、等它真的连上节点，再按 [6]，这里会换成它实际用的接管方式。' 'Gray'
    } elseif ($acc.Label -match '^加速中·') {
        # 日志适配层已经确认在加速，但网卡 / 路由层什么都没有 —— 进程级或代理级接管就长这样。
        # 2026-11-27 奇游踩到过：这一整节会落到最后的 else，打出「现在没看到接管迹象」，
        # 和上面刚写的「加速中」自相矛盾。
        Write-C '      · 接管方式：不新建隧道网卡、也不改路由表 —— 只把它认可的进程流量转给它的服务器。' 'Gray'
        Write-C '      · 所以第一层（网卡 / 路由 / 默认网关）全是空的：不是脚本没抓到，是它本来就不在这一层留痕；' 'Gray'
        Write-C '        脚本是从它自己的日志里确认「在加速 + 模式 + 节点」的。' 'Gray'
        Write-C '      · 出口 IP 拿不到：包离开本机时源地址还是你的内网地址，公网那个值是加速器机房 NAT 之后才出现的，' 'Yellow'
        Write-C '        只有对端知道；脚本自己的包又不在它的放行名单里，去问外部服务拿回来的是「没加速」的真出口。' 'Yellow'
        Write-C '      · 游戏名 / 节点名只能读它的日志：有的厂商只写 id 不写名字（奇游），有的日志干脆是密文。' 'Yellow'
        Write-C '      · 对监测的影响：延迟 / 抖动 / 丢包照常能测（测的是你到公网这一路），但归不到具体节点，' 'Cyan'
        Write-C '        也不能证明它此刻真的在转发流量。' 'Cyan'
    } elseif (($acc.Label -like '已运行*') -and $wfpB.Running) {        Write-C '      · 接管方式：内核驱动按进程过滤，不建虚拟网卡、也不改路由表。' 'Gray'
        Write-C '      · 判「在运行」的标准是「有窗口的客户端进程在跑」：完全退到托盘外面才算关了；' 'Gray'
        Write-C '        最小化到托盘仍算在运行 —— 那种情况脚本看不出它到底有没有在加速。' 'Gray'
        foreach ($drvB in @($wfpB.Drivers)) { Write-C ('        驱动：{0}' -f $drvB) 'Gray' }
        Write-C '      · 第一层（网卡 / 路由 / 默认网关）因此全都看不到它 —— 不是脚本坏了，是它本来就不动这些。' 'Gray'
        Write-C '      · 出口 IP 拿不到，因为这个值在本机上「不存在」：' 'Yellow'
        Write-C '          包离开本机时源地址还是你自己的内网地址，公网那个值是加速器机房 NAT 之后才出现的，只有对端知道；' 'Yellow'
        Write-C '          它界面里能显示，是因为服务端把值告诉了它，不是它自己算出来的。' 'Yellow'
        Write-C '          脚本自己的包又不在它的放行名单里 —— 去问外部服务，拿回来的是「没加速」的真出口。' 'Yellow'
        Write-C '      · 节点 / 游戏名 / 套餐：只在它的界面和日志里；这类产品的日志常放在 AppData 下，' 'Yellow'
        Write-C '          而且是密文或本地接口要鉴权，脚本读不出来。' 'Yellow'
        Write-C '      · 对监测的影响：延迟 / 抖动 / 丢包照常能测（测的是你到公网这一路），' 'Cyan'
        Write-C '          但这些数字归不到具体节点，也不能证明它此刻真的在加速 ——' 'Cyan'
        Write-C '          报告里记「已运行·WFP型」就是这个意思：只知道客户端开着，不知道它有没有在干活。' 'Cyan'
    } elseif ($sig.ReverseProxy) {
        Write-C '      · 接管方式：改 hosts 把域名指向本机 + 本机 443 反向代理（装了一张自签根证书）。' 'Gray'
        Write-C '      · 只改「域名解析到哪」，不改 IP 路由 —— 所以延迟 / 丢包和没开它时基本一样，' 'Cyan'
        Write-C '          别拿它和隧道型加速器的数字横着比。' 'Cyan'
        Write-C '      · 出口 IP 同样拿不到（本机没有这个值）；能测的只有链路质量。' 'Yellow'
    } elseif ($sig.Level -eq 'strong') {
        if ($acc.ProbeVia -like '加速隧道*') {
            Write-C '      · 接管方式：建虚拟网卡 + 改路由，而且是「全接管」——' 'Gray'
            Write-C '        连脚本自己发的探测包都被带进隧道了。' 'Gray'
            Write-C '      · 所以问外部服务拿到的出口 IP，就是加速后的那一个。' 'Green'
            Write-C '        这是唯一能测到「加速后真实路径」的情况。' 'Green'
        } else {
            Write-C '      · 接管方式：建虚拟网卡 + 改路由，但只是「按目标分流」不是「全接管」：' 'Gray'
            Write-C '        只接管了部分目的地，路由条数从几十到几百条不等，脚本的包没进去。' 'Gray'
            Write-C '      · 所以查回来的「出口 IP」还是你家的真出口，不是加速后的那个。' 'Yellow'
            Write-C '      · 想知道隧道里到底有没有流量：看下面「隧道流量实况」，' 'Cyan'
            Write-C '        那里列的是「本地地址＝隧道 IP」的连接，只有真被加速的流量才进得去。' 'Cyan'
        }
        Write-C '      · 节点名仍然要日志或适配器才读得到 —— 那是加速器自己知道的，系统层没有。' 'Yellow'
    } else {
        Write-C '      · 现在没看到接管迹象：网卡、路由、hosts、本机反代都没命中。' 'Gray'
        Write-C '      · 开了加速器再按 [6]，这里会按它实际的接管方式给出对应说明。' 'Gray'
    }

    if ($encN -gt 0) {
        Write-C ('      · 实测：自动找到的 {0} 个日志里，{1} 个是密文（前几百字节像 base64），读不出来。' -f $discB.Count, $encN) 'Yellow'
    }

    Write-C '      · 想知道「连着哪个中继」：看下面「推断节点」那张表（只有 TCP 能看，纯 UDP 的游戏本体看不到）。' 'DarkGray'

    $defRows = @(Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
                 Where-Object { $_.NextHop -ne '0.0.0.0' } |
                 Sort-Object { [int]$_.RouteMetric + [int]$_.InterfaceMetric })
    $defText = if ($defRows.Count -gt 0) {
        $effMet = [int]$defRows[0].RouteMetric + [int]$defRows[0].InterfaceMetric
        ('{0} -> {1}（总度量 {2}）' -f $defRows[0].NextHop, $defRows[0].InterfaceAlias, $effMet)
        if ($defRows.Count -gt 1) {
            $defText += ('；另有 {0} 条不生效的默认路由' -f ($defRows.Count - 1))
        }
        $defText
    } else { '未检测到' }
    Write-C ('  默认路由 : {0}' -f $defText)
    $proxyText = '未开启'
    if ($sig.ProxyOn) { $proxyText = '已开启' }
    Write-C ('  系统代理 : {0}' -f $proxyText)

    Write-Host ''
    Write-C '  ── Up 状态的网卡 ──' 'Cyan'
    $rows = @()
    foreach ($a in @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })) {
        $ip4 = @(Get-NetIPAddress -InterfaceIndex $a.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
                 Where-Object { $_.IPAddress -notlike '169.254.*' } | Select-Object -First 1)
        $addr = if ($ip4.Count -gt 0) { ('{0}/{1}' -f $ip4[0].IPAddress, $ip4[0].PrefixLength) } else { '—' }
        $rc = @(Get-NetRoute -InterfaceIndex $a.ifIndex -ErrorAction SilentlyContinue).Count
        $mark = if (@($sig.Adapters | Where-Object { $_.ifIndex -eq [int]$a.ifIndex }).Count -gt 0) { '命中' } else { '—' }
        $ityp = if ($null -ne $a.InterfaceType) { [int]$a.InterfaceType } else { 0 }
        $rows += ,@([string]$a.Name, ('{0}' -f $ityp), $addr, ('{0}' -f $rc), $mark)
    }
    Write-Table -Header @('网卡', '接口类型', '地址', '路由数', '判定') `
                -Align  @('Left', 'Right', 'Left', 'Right', 'Left') -Rows $rows
    Write-C '      提示：接口类型 71=无线 6=有线 131=隧道 23=PPP 53=厂商虚拟' 'DarkGray'

    # 逐家列出在场的加速器（v11.4）：冬月实测同时开 4 家 + VPN 时，以前只显示一家。
    $roster = @(Get-AccelRoster)
    $vpnRows = @()
    foreach ($pp in @($procs | Where-Object { [string]$_.Type -eq 'VPN' })) {
        $vpnRows += [pscustomobject]@{
            Vendor = [string]$pp.Name
            Type   = 'VPN'
            State  = '进程在跑'
            Why    = ('依据：' + [string]$pp.Why)
        }
    }
    if (($roster.Count + $vpnRows.Count) -gt 0) {
        Write-Host ''
        Write-C ('  ── 在场的加速器 / VPN（{0} 家）──' -f ($roster.Count + $vpnRows.Count)) 'Cyan'
        Write-AccelRoster -Rows $roster -ExtraRows $vpnRows
        Write-C '      这张表逐家回答「它在不在跑、它自己说没说在加速」；下面的「疑似进程」表讲的是凭什么认定它是加速器。' 'DarkGray'
    }
    $procs = @(Get-AccelProcess)
    Write-Host ''
    Write-C '  ── 疑似加速器 / VPN 进程 ──' 'Cyan'
    if ($procs.Count -gt 0) {
        $prRows = @()
        foreach ($p in $procs) {
            $nm = [string]$p.Name
            if ([int]$p.Count -gt 1) { $nm = ('{0} ×{1}' -f $nm, [int]$p.Count) }
            $why = [string]$p.Why
            if (-not $why) { $why = '—' }
            $prRows += ,@($nm, [string]$p.Type, [string]$p.Kind, $why, [string]$p.Path)
        }
        Write-Table -Header @('进程', '类型', '状态', '依据', '路径') -Align @('Left', 'Left', 'Left', 'Left', 'Left') -Rows $prRows
        Write-C '      依据＝凭什么认定它：名称＝路径或进程名命中名单；VPN 名称＝命中了 VPN 专项名单（Clash / WireGuard / Tailscale / openvpn …）；引擎＝它自己加载了某家 SDK 的公共组件（零件名，不是厂商名）；模块来自加速器目录＝它加载的 DLL 就在加速器/VPN 的安装目录里（v11.2 新加，比零件名硬）；标题＝窗口标题含「加速器 / VPN」（仅旁证，不单独认定）；父进程是 X＝其父进程本身就疑似（v11.2 新加，弱证据）；本地代理＝有别的进程连它的回环端口（弱证据）；本地代理中转＝再加「境外已建立 ≥3 条」（强证据）。' 'DarkGray'
        Write-C '      类型＝加速器（游戏加速器）／VPN（含 Clash、WireGuard、Tailscale 这类非游戏加速器）／加速器+VPN。' 'DarkGray'
        Write-C '      已打开＝有窗口，软件正开着；后台服务＝随系统启动的服务，软件本身没打开；无界面＝开着但没有主窗口。' 'DarkGray'
        Write-C '      ×N＝同一个 exe 起了 N 个进程（Electron 类界面常见），按路径合并成一行；只要有任意一个带窗口就算「已打开」。' 'DarkGray'
    } else {
        Write-C '      没发现（也可能是没在运行）' 'Gray'
    }

    Write-Host ''
    Write-C '  ── 已安装的日志适配器 ──' 'Cyan'
    $adapters = @(Get-AccelAdapterList)
    # 厂商名先按显示宽度补齐，保证「日志：」落在同一列（中文 2 格、英文 1 格）
    $adNameW = 6
    foreach ($ad0 in $adapters) {
        $w0 = Get-DisplayWidth ([string]$ad0.name)
        if ($w0 -gt $adNameW) { $adNameW = $w0 }
    }
    foreach ($na0 in $AccelNoAdapter) {
        $w0 = Get-DisplayWidth ([string]$na0.name)
        if ($w0 -gt $adNameW) { $adNameW = $w0 }
    }
    if ($adapters.Count -eq 0) {
        Write-C ('      一个都没有。目录：{0}' -f $AccelAdapterDir) 'Gray'
        Write-C '      这不影响监测和报告 —— 适配器只是让报告能多出「游戏名 / 节点 / 出口 IP」' 'DarkGray'
    } else {
        foreach ($ad in $adapters) {
            $nm = Format-Cell -Text ([string]$ad.name) -Width $adNameW
            $lp = Resolve-AccelLogPath -Adapter $ad
            if ($lp) {
                Write-C ('      {0}   日志：{1}' -f $nm, $lp) 'Green'
            } elseif ($ad.whenproc) {
                Write-C ('      {0}   日志：无 —— 日志是加密的，靠辅助进程判据（{1}）' -f $nm, $ad.whenproc) 'Gray'
            } else {
                Write-C ('      {0}   日志：没找到（试试手动指定路径）' -f $nm) 'Yellow'
            }
        }
    }

    foreach ($na in $AccelNoAdapter) {
        $nw = Format-Cell -Text ([string]$na.name) -Width $adNameW
        $blank = ' ' * $adNameW
        $onNow = @($procs | Where-Object { [string]$_.Name -match ([string]$na.process) }).Count -gt 0
        if ($onNow) { $stTxt = '客户端现在开着' } else { $stTxt = '客户端现在没开' }
        Write-C ('      {0}   日志：无 —— {1}' -f $nw, $na.reason) 'Gray'
        Write-C ('      {0}   {1}' -f $blank, $na.reason2) 'Gray'
        Write-C ('      {0}   → {1}（{2}）' -f $blank, $na.limit, $stTxt) 'DarkGray'
    }

    $disc = @(Get-AccelDiscoveredLog)
    if ($disc.Count -gt 0) {
        Write-Host ''
        Write-C '  ── 自动找到的日志（进程反查路径，还缺适配器） ──' 'Cyan'
        $kindMap = @{}
        foreach ($p in $procs) {
            if (-not $kindMap.ContainsKey([string]$p.Name)) { $kindMap[[string]$p.Name] = [string]$p.Kind }
        }
        $dcRows = @()
        foreach ($d in $disc) {
            $k2 = ''
            if ($kindMap.ContainsKey([string]$d.Proc)) { $k2 = [string]$kindMap[[string]$d.Proc] }
            $dcRows += ,@([string]$d.Proc, $k2, [string]$d.Path)
        }
        Write-Table -Header @('进程', '状态', '日志路径') -Align @('Left', 'Left', 'Left') -Rows $dcRows
        Write-C '      以上路径是脚本自己搜出来的，缓存会记下来；把这几行发我就能写适配器。' 'DarkGray'
    }

    Write-Host ''
    # ── 隧道流量实况 ──
    # 「隧道建好了」和「流量真在里面」是两件事，这两件最容易被混成一件。
    $tt = Get-TunnelTraffic
    if ($tt) {
        Write-Host ''
        Write-C '  ── 隧道流量实况（本地地址＝隧道 IP 的连接，才是真被加速的） ──' 'Cyan'
        Write-C ('     隧道网卡：{0}     地址：{1}' -f ($tt.Names -join '、'), ($tt.Addrs -join '、')) 'Gray'
        if ($tt.Total -eq 0) {
            Write-C '     当前一条都没有 —— 隧道建好了，但此刻没东西在用它。' 'Yellow'
            Write-C '     常见原因：游戏没开 / 加速还没真正开始 / 它只接管了此刻你没在用的服务。' 'Gray'
        } else {
            $tRows = @()
            foreach ($r in @($tt.Rows)) {
                $g2    = Resolve-IpPlace -Ip $r.Remote
                $place = ''
                $side  = '未查到'
                if ($null -ne $g2) {
                    $place = Format-GeoPlace -Geo $g2
                    $side  = '境内'
                    if ([string]$g2.Country -and ([string]$g2.Country -ne '中国')) { $side = '境外' }
                }
                # Write-Table 按列号取值，所以这里要传字符串数组；传对象会把整行渲染成 @{...}。
                $tRows += ,@([string]$r.Proc, ('{0}:{1}' -f $r.Remote, $r.Port), [string]$r.N, $place, $side)
            }
            Write-Table -Header @('进程', '对端', '条数', '归属地', '内外') -Align @('Left', 'Left', 'Right', 'Left', 'Left') -Rows $tRows
            Write-C ('     共 {0} 条 —— 这些才是真被加速的流量。' -f $tt.Total) 'DarkGray'
        }
    }

    Write-C '  ── 推断节点（进程连接表 → 归属地；只能看到中继，看不到出口 IP） ──' 'Cyan'
    $peerList = @(Get-RelayNode)
    if ($peerList.Count -eq 0) {
        Write-C '      没有找到对外连接（游戏 / 加速器都没在跑，或者全是 UDP）' 'Gray'
    } else {
        $sorted = @($peerList | Sort-Object -Property @{ Expression = { $_.Foreign }; Descending = $true },
                                                    @{ Expression = { [bool]$_.IsAccel }; Descending = $false },
                                                    @{ Expression = { $_.Proc };    Descending = $false })
        $nrRows = @()
        foreach ($nr in $sorted) {
            $flag = '境内'
            if ($nr.Foreign) { $flag = '境外' }
            $plc = '（还没查到）'
            if ($nr.Place) { $plc = $nr.Place }
            $kind = '游戏'
            if ($nr.IsAccel) { $kind = '加速器自身' }
            $nrRows += ,@([string]$nr.Ip, $plc, [string]$nr.Proc, $kind, $flag)
        }
        Write-Table -Header @('对端', '归属地', '进程', '类型', '内外') -Align @('Left', 'Left', 'Left', 'Left', 'Left') -Rows $nrRows
        Write-C '      「加速器自身」那几行是它自己的控制通道 / 登录 / 埋点 / CDN（1883 是 MQTT），不是你的游戏在走的中继。' 'DarkGray'
        Write-C '      「游戏」那几行才算节点；只有它们才会计入报告里的「推断节点」表。' 'DarkGray'
        Write-C '      标「境外」的那几行就是疑似中继。中继在香港 ≠ 你已经以香港 IP 出门 —— 出口 IP 本机拿不到。' 'DarkGray'
        Write-C '      归属地来源：ip-api.com 的免费 IP 库（按「谁拿了这个 IP 段」推断到城市），不是加速器给的，也不是脚本猜的。' 'DarkGray'
        Write-C '      CDN / 云机房 IP 常被标成机房所在地，所以城市可能有偏差 —— 那是 IP 库的误差，不是脚本判断错。' 'DarkGray'
        Write-C '      另外它偶尔会返繁体（紐約 / 中華人民共和國），国家名我统一成简体了，城市名照它给的，没改。' 'DarkGray'
        Write-C '      脚本只做「查到什么印什么」，查不到就留空不瞎写；结果缓存在 加速器适配\_节点缓存.txt，30 天有效。' 'DarkGray'
    }

    Write-Host ''
    Write-C '  ── 如果上面有你正在用的加速器，但状态认不出来 ──' 'Cyan'
    Write-C '      把这个加速器的主程序路径（上面「疑似进程」里那一行）告诉任意 AI 智能体（如 DSH / Claude / Codex 等），' 'Gray'
    Write-C '      就能给它写一个 .ini 适配器，下次报告里就有游戏名、节点、出口 IP。' 'Gray'
    Write-Host ''
}



function Initialize-LogCsv {
    if (-not (Test-Path $LogCsv)) {
        [System.IO.File]::WriteAllText($LogCsv, $CsvHeader + "`r`n", $Utf8Bom)
        return
    }

    $lines = @([System.IO.File]::ReadAllLines($LogCsv))
    if ($lines.Count -eq 0) {
        [System.IO.File]::WriteAllText($LogCsv, $CsvHeader + "`r`n", $Utf8Bom)
        return
    }

    $oldHeader = $lines[0].TrimStart([char]0xFEFF)
    if ($oldHeader.Trim() -eq $CsvHeader) { return }

    # 旧文件迁移：按列名把每一行搬到新表头的位置上，缺的列留空。
    # 这样 v2 采到的数据一行都不会丢，只是新列是空的。
    $oldCols = @($oldHeader -split ',')
    $newCols = @($CsvHeader -split ',')

    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append($CsvHeader).Append("`r`n")

    for ($i = 1; $i -lt $lines.Count; $i++) {
        $raw = $lines[$i]
        if ([string]::IsNullOrWhiteSpace($raw)) { continue }
        $vals = @($raw -split ',')
        $out  = @()
        foreach ($nc in $newCols) {
            $pos = [array]::IndexOf($oldCols, $nc)
            if ($pos -ge 0 -and $pos -lt $vals.Count) { $out += $vals[$pos] } else { $out += '' }
        }
        [void]$sb.Append(($out -join ',')).Append("`r`n")
    }

    [System.IO.File]::WriteAllText($LogCsv, $sb.ToString(), $Utf8Bom)
}

# ────────────────  开机自启（关机/重启后自动恢复采样）  ────────────────
#
# 为什么用注册表 Run 项，而不是计划任务 / 启动文件夹 + .bat：
#   启动文件夹里放 .bat  → 会常驻一个 cmd.exe 中间层，白白多几 MB；
#   计划任务             → 要注册到任务计划服务，用户明确说过不要；
#   Run 项直接写 powershell → 开机只起 1 个进程，没有中间层，最省。
#
# 唯一的代价：控制台程序从 Run 项启动时会有一瞬黑框闪过（Windows 老毛病），
# 之后就完全隐藏在后台了。-WindowStyle Hidden 能把它压到最短。

function Get-AutostartCommand {
    # 和「手动开」用同一个解释器：手动走 pwsh.exe（找不到才退 powershell.exe）。
    # 2026-11-29 实测：开机自启走的是 powershell 5.1，14:59:01 起了一轮就无声死掉
    # （无托管异常、无 WER、无退出码），而手动用 pwsh 7 一直稳 —— 先统一引擎，少一个变量。
    # 2026-11-30 实测：写裸 'pwsh.exe' 时，开机自启那次没留下任何痕迹（无进程、无日志、事件日志也干净）
    # —— 登录瞬间 PATH 未必已经铺好，所以这里一律解析成【绝对路径】再写进注册表。
    $exe = 'pwsh.exe'
    $cand = Get-Command pwsh.exe -ErrorAction SilentlyContinue
    if ($cand -and $cand.Source -and (Test-Path -LiteralPath $cand.Source)) {
        $exe = $cand.Source
    }
    else {
        $exe = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        if (-not (Test-Path $exe)) { $exe = 'powershell.exe' }
    }
    # -NonInteractive：没人看着它，别等任何输入；-WindowStyle Hidden：不占屏幕
    return ('"{0}" -NoProfile -NonInteractive -WindowStyle Hidden -ExecutionPolicy Bypass -File "{1}" -Action Run' -f $exe, $MyPath)
}

function Get-AutostartState {
    $v = $null
    try {
        $v = (Get-ItemProperty -Path $RunKeyPath -Name $RunValueName -ErrorAction Stop).$RunValueName
    }
    catch { $v = $null }
    return [pscustomobject]@{
        Enabled = (-not [string]::IsNullOrWhiteSpace([string]$v))
        Command = [string]$v
    }
}

function Show-Autostart {
    # 按一次切换一次：开了就关、关了就打，不需要再打字确认。
    $st = Get-AutostartState
    Write-Host ""
    Write-C "── 开机自启 ──" 'Cyan'

    if ($st.Enabled) {
        Remove-ItemProperty -Path $RunKeyPath -Name $RunValueName -ErrorAction SilentlyContinue
        Write-C "  已关闭：以后开机不会自动开始采样。" 'Yellow'
        Write-C "  （想恢复就再按一次 [8]）" 'Gray'
    }
    else {
        if (-not (Test-Path $MyPath)) {
            Write-C "  开启失败：找不到脚本本体" 'Red'
            Write-C ("    " + $MyPath) 'DarkGray'
            return
        }
        $cmd = Get-AutostartCommand
        New-ItemProperty -Path $RunKeyPath -Name $RunValueName -Value $cmd -PropertyType String -Force | Out-Null
        Write-C "  已开启：以后每次开机都会在后台自动开始采样。" 'Green'
        Write-C "  不用再记得按 [1]，关机/重启也不会把数据断掉。" 'Green'
    }

    $st2 = Get-AutostartState
    Write-Host ""
    if ($st2.Enabled) {
        Write-C "  当前状态 : 已开启" 'Green'
        Write-C ("  注册表项 : {0}\{1}" -f $RunKeyPath, $RunValueName) 'DarkGray'
        Write-C ("  启动命令 : {0}" -f $st2.Command) 'DarkGray'
    }
    else {
        Write-C "  当前状态 : 未开启（默认就是关的）" 'Gray'
    }

    Write-Host ""
    Write-C "  说明 :" 'DarkGray'
    Write-C "    开机只起 1 个 powershell 进程，不挂 cmd 中间层、不建计划任务、不装服务 —— 这是最省内存的做法。" 'DarkGray'
    Write-C "    写的只是当前用户 HKCU 下的一个启动项，不需要管理员权限；删掉那一条就彻底失效。" 'DarkGray'
    Write-C "    开机时可能有一瞬黑框闪过（控制台程序的老毛病），随后完全隐藏在后台。" 'DarkGray'
    Write-Host ""
}

function Get-MonitorPid {
    if (-not (Test-Path $PidFile)) { return $null }
    $text = Get-Content $PidFile -ErrorAction SilentlyContinue | Select-Object -First 1
    if ([string]::IsNullOrWhiteSpace($text)) { return $null }
    $procId = 0
    if (-not [int]::TryParse($text.Trim(), [ref]$procId)) {
        Remove-Item $PidFile -Force -ErrorAction SilentlyContinue
        return $null
    }
    $proc = Get-Process -Id $procId -ErrorAction SilentlyContinue
    if ($proc -and $proc.ProcessName -match 'pwsh|powershell') { return $procId }
    Remove-Item $PidFile -Force -ErrorAction SilentlyContinue
    return $null
}

# 读 CSV 最后一行的时间，返回「距现在多少分钟」；读不到返回 $null。
# 「进程还在、但数据早停了」是最隐蔽的故障（假活），巡检必须能看出来。
function Get-SampleAgeMin {
    if (-not (Test-Path -LiteralPath $LogCsv)) { return $null }
    try {
        $lines = @(Get-Content -LiteralPath $LogCsv -ErrorAction Stop)
        if ($lines.Count -lt 2) { return $null }
        $hdr = @($lines[0] -split ',')
        $idx = 0
        for ($i = 0; $i -lt $hdr.Count; $i++) {
            if ($hdr[$i].Trim().Trim('"') -eq '时间') { $idx = $i; break }
        }
        $last = @($lines[$lines.Count - 1] -split ',')
        if ($last.Count -le $idx) { return $null }
        $dt = [datetime]::ParseExact($last[$idx].Trim().Trim('"'), 'MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
        $age = [math]::Round(((Get-Date) - $dt).TotalMinutes, 0)
        if ($age -lt 0) { $age += 525600 }   # 跨年
        return $age
    }
    catch { return $null }
}

# 巡检（-Action Ensure）：给「开机自启悄悄死掉」这种事兜底。
# 计划任务每 N 分钟调它一次：进程没了就拉起来，进程在但数据停了就重启它。
function Invoke-Ensure {
    $procId = Get-MonitorPid
    $age    = Get-SampleAgeMin
    $ageTxt = if ($null -eq $age) { '读不到' } else { ('{0} 分钟前' -f [int]$age) }

    if (-not $procId) {
        Write-RunLog ('巡检：监控没在跑（最后数据 {0}），拉起' -f $ageTxt)
        Start-Monitor
        return
    }

    # 一轮约 20 秒采样 + 20 秒间隔，超过 6 分钟没有新数据一定不正常
    if ($null -ne $age -and $age -gt 6) {
        Write-RunLog ('巡检：进程在（PID={0}）但最后数据是 {1}，判定假活，先停再拉' -f $procId, $ageTxt)
        & $PSCommandPath -Action Stop | Out-Null
        Start-Sleep -Seconds 2
        Start-Monitor
        return
    }

    Write-RunLog ('巡检：正常（PID={0}，最后数据 {1}）' -f $procId, $ageTxt)
}
# ─────────────────────────────  各个动作  ─────────────────────────────

function Start-Monitor {
    $running = Get-MonitorPid
    if ($running) {
        Write-C "监控已经在运行了（PID $running），不用重复启动。" 'Yellow'
        return
    }

    $exe = 'powershell.exe'
    if (Get-Command pwsh.exe -ErrorAction SilentlyContinue) { $exe = 'pwsh.exe' }

    $gw = Resolve-Gateway
    $argList = @(
        '-NoProfile'
        '-ExecutionPolicy', 'Bypass'
        '-File', "`"$MyPath`""
        '-Action', 'Run'
        '-Gateway', "`"$gw`""
        '-WanIp', $script:TargetIp
        '-IntervalSec', $IntervalSec
        '-PacketCount', $PacketCount
        '-GapMs', $GapMs
        '-TimeoutMs', $TimeoutMs
    )
    if (-not [string]::IsNullOrWhiteSpace($OutFile)) {
        $argList += @('-OutFile', "`"$LogCsv`"")
    }

    $proc = Start-Process -FilePath $exe -ArgumentList $argList -WindowStyle Hidden -PassThru
    Start-Sleep -Seconds 3

    if (-not $proc -or $proc.HasExited) {
        # 开机自启时控制台是隐藏的，这条错误以前只打屏幕 = 等于没记。
        # 现在同时写进运行日志，事后才有据可查。
        $code = ''
        if ($proc) { try { $code = "（退出码 $($proc.ExitCode)）" } catch { $code = '' } }
        Write-RunLog ('启动失败：后台进程刚开始就退出了{0}' -f $code)
        Write-C "启动失败：后台进程刚开始就退出了。" 'Red'
        Write-C "可以手动运行下面这条看报错：" 'Gray'
        Write-C "  powershell -NoProfile -ExecutionPolicy Bypass -File `"$MyPath`" -Action Run" 'Gray'
        return
    }

    Set-Content -Path $PidFile -Value $proc.Id -Encoding ASCII
    Write-RunLog ('已启动：PID={0}（父进程 PID={1}）' -f $proc.Id, $PID)
    Initialize-LogCsv

    Write-C ""
    Write-C "  监控已启动" 'Green'
    Write-C "    进程 PID : $($proc.Id)" 'Gray'
    $gwShow = if ([string]::IsNullOrWhiteSpace($gw)) { '未检测到（本轮只测公网）' } else { $gw }
    Write-C "    探测网关 : $gwShow" 'Gray'
    Write-C "    探测公网 : $script:TargetIp" 'Gray'
    Write-C "    采样方式 : 网关与公网同时各打 ${PacketCount} 个包，包间隔 ${GapMs}ms（一轮约 $([math]::Round($PacketCount * $GapMs / 1000)) 秒）" 'Gray'
    Write-C "    轮次间隔 : 每 $IntervalSec 秒一轮" 'Gray'
    Write-C "    数据文件 : $LogCsv" 'Gray'
    Write-C ""
    Write-C "  它会在后台默默记录，关掉这个窗口也不影响。" 'Cyan'
    Write-C "  回来点菜单里的 [4] 就能看到分析报告。" 'Cyan'
    Write-C ""
}

function Stop-Monitor {
    $procId = Get-MonitorPid
    if (-not $procId) {
        Write-C "当前没有在监控。" 'Yellow'
        return
    }
    Stop-Process -Id $procId -Force
    Remove-Item $PidFile -Force -ErrorAction SilentlyContinue
    Write-RunLog ('手动停止：PID={0}' -f $procId)

    Write-C ""
    Write-C "  监控已停止（PID $procId）" 'Green'
    Write-C "  数据还留着：$LogCsv" 'Gray'

    # 停止是「这一段记录结束」的时刻，顺手把当前报告存一份，免得回头没处查。
    $snap = Save-ReportSnapshot -Reason '手动停止'
    if ($snap) {
        Write-C ""
        Write-C "  本次报告已自动存档：" 'Green'
        Write-C ("    {0}" -f $snap) 'Gray'
        Write-C "  以后按菜单 [7] 就能翻看所有历史报告。" 'Gray'
    }
    else {
        Write-C "  （报告存档失败，详情见 运行日志.txt）" 'Yellow'
    }

    Write-C ""
    Write-C "  想看分析结果，点菜单 [4]。" 'Gray'
    Write-C ""
}

function Show-Status {
    $procId   = Get-MonitorPid
    $linkInfo = Get-ActiveLinkInfo
    $gw       = Resolve-Gateway

    Write-Host ""
    Write-C "── 当前状态 ──" 'Cyan'

    if ($procId) {
        Write-C ("  监控     : 运行中 (PID {0})" -f $procId) 'Green'
    } else {
        Write-C  "  监控     : 未运行" 'Yellow'
    }

    # 内存占用：它是常驻后台进程，跑一整天会不会越吃越多，看这个数最直接。
    # 「工作集」= 进程实际占用的物理内存，任务管理器里那一列就是它；
    # 但它包含与其他进程共享的 .NET 运行时页面（同一台机器上空的 pwsh 工作集就有 80 MB），
    # 看着会比真实占用大两三倍，所以同时给出「私有内存」—— 那才是它自己真正拿走的。
    $memShow  = '—（未运行）'
    $memColor = 'DarkGray'
    $memNote  = ''
    if ($procId) {
        try {
            $mp     = Get-Process -Id $procId -ErrorAction Stop
            $wsMb   = $mp.WorkingSet64 / 1MB
            $privMb = $mp.PrivateMemorySize64 / 1MB
            $memShow  = ('工作集 {0:N1} MB / 私有 {1:N1} MB' -f $wsMb, $privMb)
            $memColor = if ($privMb -ge 200) { 'Yellow' } else { 'Gray' }
            $memNote  = '工作集含共享页面，判断真实占用看「私有」'
        }
        catch {
            $memShow  = '读不到（进程可能刚退出）'
            $memColor = 'DarkYellow'
        }
    }
    Write-C ("  内存     : {0}" -f $memShow) $memColor
    if ($memNote) { Write-C ("             （{0}）" -f $memNote) 'DarkGray' }
    $asState = Get-AutostartState
    if ($asState.Enabled) { Write-C "  开机自启 : 已开启（关机重启后自动恢复）" 'Green' }
    else { Write-C "  开机自启 : 未开启（按 [8] 开启）" 'DarkGray' }
    Write-C ("  连接     : {0}    链路 {1}    [{2}]" -f $linkInfo.Name, $linkInfo.LinkSpeed, $linkInfo.Alias)
    $gwShow = if ([string]::IsNullOrWhiteSpace($gw)) { '未检测到（只测公网）' } else { $gw }
    Write-C ("  默认网关 : {0}" -f $gwShow)
    Write-C ("  探测目标 : {0}" -f $script:TargetIp)

    $acc = Get-AccelState
    $accColor = switch -Wildcard ($acc.Label) {
        '未加速'  { 'Yellow' }
        '不确定'  { 'DarkYellow' }
        '加速中*' { 'Green' }
        default   { 'Cyan' }
    }
    Write-C ("  加速器   : {0}" -f $acc.Label) $accColor
    # 逐家点名要 roster。注意：v11.5 里曾把 Show-Status 这处的 `$roster = @(Get-AccelRoster)`
    # 当成「重复计算」删掉了，结果下面「同时在场的加速器」那张表一直拿到 $null、再没打印过 ——
    # 这里补回来，并且提前到「加速器」这行之前算，好顺手把多家同时加速的名字说出来。
    $roster = @(Get-AccelRoster)
    # 多家同时加速时，主判定只报一家 —— 补一行把其余几家的名字说出来（明细在下面的逐家表）
    $accOnS = @($roster | Where-Object { [string]$_.State -eq '加速中' })
    if ($accOnS.Count -ge 2) {
        Write-C ('  同时在加速 : {0}（{1} 家）' -f (($accOnS | ForEach-Object { [string]$_.Vendor }) -join '、'), $accOnS.Count) 'Green'
    }

    if ($acc.Connected) {
        # 有的加速器只记 gameid、记不到游戏名（CC 就是这样），但区服是有的 ——
        # 这种情况下把 <区服> 单独显示出来，别让一个有用的字段被「日志里没写」一起吞掉。
        $gameShow = if ($acc.Game) {
            if ($acc.Region) { "$($acc.Game) <$($acc.Region)>" } else { $acc.Game }
        } elseif ($acc.Region) { "<$($acc.Region)>（日志里没写游戏名）" }
        else { '（日志里没写）' }
        $dash = { param($v) if ([string]::IsNullOrWhiteSpace($v)) { '—' } else { $v } }
        if ($accOnS.Count -ge 2) {
            # 多家同时加速时，这四行原来只写「主判定那一家」的值，看着像其余几家没有游戏 / 节点。
            # 改成一行一家，标签沿用原来的叫法；续行缩到冒号右侧（4 字标签 13 列、3 字标签 11 列）。
            $pad4 = '             '
            $pad3 = '           '
            $miGame = New-Object System.Collections.ArrayList
            $miNode = New-Object System.Collections.ArrayList
            $miSrv  = New-Object System.Collections.ArrayList
            $miEgr  = New-Object System.Collections.ArrayList
            foreach ($ao in $accOnS) {
                $nmv = [string]$ao.Vendor
                $gv  = [string]$ao.Game
                $rv  = [string]$ao.Region
                if ($gv) {
                    if ($rv) { $gd = ('{0} <{1}>' -f $gv, $rv) } else { $gd = $gv }
                } elseif ($rv) {
                    $gd = ('<{0}>（日志里没写游戏名）' -f $rv)
                } else {
                    $gd = '日志里没写'
                }
                [void]$miGame.Add(('{0} {1}' -f $nmv, $gd))
                [void]$miNode.Add(('{0} {1}' -f $nmv, (& $dash $ao.Node)))
                [void]$miSrv.Add( ('{0} {1}' -f $nmv, (& $dash $ao.Server)))
                [void]$miEgr.Add( ('{0} {1}' -f $nmv, (& $dash $ao.Egress)))
            }
            Write-C ('  加速游戏 : {0}' -f $miGame[0])
            for ($mi = 1; $mi -lt $miGame.Count; $mi++) { Write-C ('{0}{1}' -f $pad4, $miGame[$mi]) }
            Write-C ('  当前节点 : {0}' -f $miNode[0])
            for ($mi = 1; $mi -lt $miNode.Count; $mi++) { Write-C ('{0}{1}' -f $pad4, $miNode[$mi]) }
            Write-C ('  服务器   : {0}' -f $miSrv[0])
            for ($mi = 1; $mi -lt $miSrv.Count; $mi++) { Write-C ('{0}{1}' -f $pad3, $miSrv[$mi]) }
            Write-C ('  加速出口 : {0}' -f $miEgr[0])
            for ($mi = 1; $mi -lt $miEgr.Count; $mi++) { Write-C ('{0}{1}' -f $pad4, $miEgr[$mi]) }
            Write-C ('  探测走   : {0}' -f $acc.ProbeVia)
            Write-C '             这一行是「脚本自己那一包」的去向，不分厂商 —— 各家真正走哪条，看上表「模式」那列' 'DarkGray'
        } else {
            Write-C ("  加速游戏 : {0}" -f $gameShow)
            Write-C ("  当前节点 : {0}" -f (& $dash $acc.Node))
            Write-C ("  服务器   : {0}" -f (& $dash $acc.Server))
            Write-C ("  加速出口 : {0}" -f (& $dash $acc.EgressIp))
            Write-C ("  探测走   : {0}" -f $acc.ProbeVia)
        }
        # 加速中但探测包没进隧道 —— 这时「最近 5 轮」的延迟测的是原始链路，
        # 不是游戏流量走的那条加速链路，不说清楚会被当成「加速后还这么慢」。
        if ($acc.ProbeVia -like '直连*') {
            Write-C "  提示     : 加速中，但探测包走的是直连 —— 下面最近几轮是你的原链路，不代表游戏链路" 'DarkYellow'
        }
    }
    if (@($acc.Signals.Evidence).Count -gt 0) {
        Write-C ("  判定依据 : {0}" -f (@($acc.Signals.Evidence) -join '；')) 'DarkGray'
    }
    if ($acc.Note) {
        # 注常常是两段（为什么用不了 + 此刻状态）拼起来的，整段一行会折行顶格、看着像排版坏了。
        # 按「；」拆开分条，续行对齐到冒号后面（"加速器说明 : " 折合 13 个显示列）。
        $np = @(([string]$acc.Note) -split '；' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        if ($np.Count -gt 0) {
            Write-C ("加速器说明 : {0}" -f $np[0]) 'DarkGray'
            for ($ni = 1; $ni -lt $np.Count; $ni++) { Write-C ("             {0}" -f $np[$ni]) 'DarkGray' }

        }

    }



    # 多家同时在场时逐个列出来（v11.4）。只有一家就省掉这张表 —— 上面那些行已经把
    # 游戏 / 节点 / 服务器 / 出口都写全了，再列一遍是重复。
    # roster 已经在函数开头算过了，这里直接用
    if ($roster.Count -ge 2) {
        Write-Host ''
        Write-C ('  同时在场的加速器：{0} 家（上面只展开了其中一家）' -f $roster.Count) 'Cyan'
        Write-AccelRoster -Rows $roster
    }

    if (Test-Path $LogCsv) {
        Initialize-LogCsv
        $rows = @(Import-Csv $LogCsv)
        $n    = $rows.Count
        # 「记录了多少分钟」算的是真正在打包的时间，不含每轮之间的等待
        $mins = [math]::Round($n * $PacketCount * $GapMs / 60000, 0)
        Write-C ("  已记录   : {0} 轮（约 {1} 分钟的数据）" -f $n, $mins)

        # 「最后采样」是判断它有没有在干活最直接的证据：
        # 进程可能在（但卡住了），也可能不在（被停掉或被终止），光看「运行中/未运行」不够。
        if ($n -gt 0) {
            $lastStr = [string]$rows[-1].'时间'
            $ageMin  = $null
            try {
                $lastDt = [datetime]::ParseExact($lastStr, 'MM-dd HH:mm:ss', [Globalization.CultureInfo]::InvariantCulture)
                $ageMin = [math]::Round(((Get-Date) - $lastDt).TotalMinutes, 0)
                if ($ageMin -lt 0) { $ageMin += 525600 }   # 跨年（12-31 -> 01-01）时补一年
            } catch { $ageMin = $null }

            if ($null -eq $ageMin) {
                Write-C ("  最后采样 : {0}（时间看不懂，无法计算）" -f $lastStr) 'DarkGray'
            } else {
                if ($ageMin -lt 1) { $ageShow = '刚刚' }
                elseif ($ageMin -lt 60) { $ageShow = ('{0} 分钟前' -f [int]$ageMin) }
                else { $ageShow = ('{0} 小时 {1} 分钟前' -f [int][math]::Floor($ageMin / 60), [int]($ageMin % 60)) }

                if ($ageMin -le 2) { $ageColor = 'Green' }
                elseif ($ageMin -le 15) { $ageColor = 'Yellow' }
                else { $ageColor = 'DarkGray' }
                Write-C ("  最后采样 : {0}（{1}）" -f $lastStr, $ageShow) $ageColor

                if ($procId) {
                    # 刚点「开始」的前几十秒，CSV 里最新一条还是上一轮的，会被误判成「卡住」。
                    # 所以先比一次进程启动时间：最后采样早于进程启动 = 这轮还没写出第一条，不是卡住。
                    $procStart = $null
                    try { $procStart = (Get-Process -Id $procId -ErrorAction Stop).StartTime } catch { $procStart = $null }
                    $roundSec  = [int]($PacketCount * $GapMs / 1000)   # 一轮纯采样时长
                    $safeSec   = $roundSec + 30                        # 再留 30 秒余量（写盘、读加速器日志）

                    if ($null -ne $procStart -and $lastDt -lt $procStart) {
                        $sinceStart = [int]((Get-Date) - $procStart).TotalSeconds
                        if ($sinceStart -le $safeSec) {
                            Write-C ("  提示     : 刚启动 {0} 秒，第一轮还在采样（一轮约 {1} 秒），暂时没有新数据是正常的" -f $sinceStart, $roundSec) 'Yellow'
                        } else {
                            Write-C ("  警告     : 进程 {0} 已启动 {1} 秒，还没写出第一条数据 —— 去 运行日志.txt 看看" -f $procId, $sinceStart) 'Red'
                        }
                    }
                    elseif ($ageMin -gt 2) {
                        Write-C ("  警告     : 进程还在（PID {0}），但已经 {1} 分钟没写数据 —— 可能卡住了" -f $procId, [int]$ageMin) 'Red'
                    }
                }
                elseif ($ageMin -le 30) {
                    Write-C  "  提示     : 进程已不在，而数据是最近 30 分钟内断的 —— 去 运行日志.txt 看有没有「手动停止」" 'Yellow'
                }
            }
        }

        if ($n -gt 0) {
            Write-C "── 最近 5 轮 ──" 'Cyan'
            $recent = @($rows | Select-Object -Last 5)
            $rRows  = @()
            $rColors = @()
            foreach ($x in $recent) {
                $rRows += ,@(
                    [string]$x.'时间',
                    ("{0}ms" -f (ToInt $x.'公网_平均ms')),
                    ("{0}ms" -f (ToInt $x.'公网_抖动ms')),
                    ("{0}%"  -f (ToInt $x.'公网_丢包')),
                    [string]$x.'判定'
                )
                if ($x.'判定' -eq '正常') { $rColors += 'Gray' } else { $rColors += 'Yellow' }
            }
            Write-Table -Header @('时间', '公网延迟', '公网抖动', '丢包', '判定') `
                        -Align  @('Left', 'Right', 'Right', 'Right', 'Left') `
                        -Rows   $rRows -RowColors $rColors
        }
    } else {
        Write-C "  已记录   : 还没有数据文件（没启动过）" 'Yellow'
    }
    Write-Host ""
}

function Show-Report {
    if (-not (Test-Path $LogCsv)) {
        Write-C ""
        Write-C "还没有监控数据。先让它跑一段时间再来。" 'Yellow'
        Write-C ""
        return
    }

    Initialize-LogCsv    # 顺手把旧表头迁移成新表头，幂等

    $rows = @(Import-Csv $LogCsv)
    if ($rows.Count -eq 0) {
        Write-C "数据文件是空的（可能刚启动还没采到第一轮）。" 'Yellow'
        return
    }

    # ── 按「当前规则」重算每一轮的判定 ──
    # CSV 里的判定是写入那一刻算的。规则改过两次（11-26 加网关判据、11-27 把 5% 丢包算正常），
    # 不重算的话，同一天上午和下午用的不是同一把尺子，今天和昨天也没法横比。
    # 只改内存里这一份，CSV 原值一个字节都不动。
    $recalced = 0
    foreach ($r in $rows) {
        $wanObj = [pscustomobject]@{
            Avg    = $r.'公网_平均ms'
            Jitter = $r.'公网_抖动ms'
            Loss   = $r.'公网_丢包'
        }
        $hasGw = $false
        $gwObj = $null
        if ($r.PSObject.Properties['网关_平均ms'] -and -not [string]::IsNullOrWhiteSpace([string]$r.'网关_平均ms')) {
            $hasGw = $true
            $gwObj = [pscustomobject]@{ Avg = $r.'网关_平均ms'; Loss = $r.'网关_丢包' }
        }
        $corr = ([string]$r.'同步尖峰' -eq '是')
        $nv = Get-Verdict -Wan $wanObj -Gw $gwObj -HasGateway $hasGw -Correlated $corr
        if ($nv -and $nv -ne [string]$r.'判定') {
            $r.'判定' = $nv
            $recalced++
        }
    }

    $total  = $rows.Count
    $bad    = @($rows | Where-Object { $_.'判定' -ne '正常' })
    $okRate = if ($total -gt 0) { 1 - ($bad.Count / $total) } else { 0 }

    Write-Host ""
    Write-C "================= 网络质量报告 =================" 'Cyan'
    Write-C ("  采样 {0} 轮      异常 {1} 轮      正常率 {2:P0}" -f $total, $bad.Count, $okRate) 'White'
    if ($recalced -gt 0) {
        Write-C ("  其中 {0} 轮的判定已按当前规则重算（CSV 里的原始记录没改，只是这份报告按新尺子看）" -f $recalced) 'DarkGray'
    }
    Write-Host ""

    # ── 判定分布 ──
    $order = @('正常', '轻微抖动', '空口尖峰', '空口丢包', '空口拥塞', '空口延迟高', '出口抖动', '出口延迟高', '出口丢包', '出口拥塞', 'WiFi空口异常', '无法探测')

    $counts = @{}
    foreach ($r in $rows) {
        $k = [string]$r.'判定'
        if ([string]::IsNullOrWhiteSpace($k)) { $k = '（旧记录）' }
        $counts[$k] = (ToInt $counts[$k]) + 1
    }

    $keys = @($counts.Keys | Sort-Object -Property @{ Expression = {
        $i = [array]::IndexOf($order, $_)
        if ($i -lt 0) { 99 } else { $i }
    } })

    $distRows   = @()
    $distColors = @()
    foreach ($k in $keys) {
        $c = ToInt $counts[$k]
        $distRows += ,@($k, [string]$c, ('{0:P1}' -f ($c / $total)))
        if ($k -eq '正常') { $distColors += 'Green' } else { $distColors += 'Yellow' }
    }
    Write-Table -Header @('判定', '轮数', '占比') -Align @('Left', 'Right', 'Right') -Rows $distRows -RowColors $distColors
    Write-Host ""

    # 旧版（v2）的数据分不出「空口尖峰」和「出口抖动」——当时网关和公网是
    # 前后各打 20 秒，同一次卡顿只可能被其中一段抓到。历史行改不了，说明一下。
    $newRows = @($rows | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_."公网峰值ms") }).Count
    if (($total - $newRows) -gt 0) {
        Write-C "  词表已按当前规则统一；旧词表里的「WiFi空口异常」已拆成「空口尖峰 / 空口丢包」，不会再出现在这张表里。" 'DarkGray'
        Write-Host ""
    }

    # ---- 加速器使用情况：按状态、按节点 ----
    # 同一个「公网延迟」在不同模式下含义不同：路由模式会被塞进隧道，进程模式是直连。
    # 所以这一节的作用是提醒「这批数字是在什么状态下采的」，不是拿来横着比的。
    $accRows = @($rows | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_."加速状态") })
    if ($accRows.Count -gt 0) {
        Write-C "── 加速器使用情况 ──" 'Cyan'

        $dist = @()
        foreach ($g in ($accRows | Group-Object { [string]$_."加速状态" } | Sort-Object Name)) {
            $lat  = @($g.Group | ForEach-Object { ToInt $_."公网_平均ms" })
            $jit  = @($g.Group | ForEach-Object { ToInt $_."公网_抖动ms" })
            $badN = @($g.Group | Where-Object { $_.'判定' -ne '正常' }).Count
            $dist += ,@(
                [string]$g.Name,
                [string]$g.Count,
                ("{0}ms" -f [int](($lat | Measure-Object -Average).Average)),
                ("{0}ms" -f [int](($jit | Measure-Object -Average).Average)),
                ("{0}%"  -f [int](100 * $badN / $g.Count))
            )
        }
        Write-Table -Header @('加速状态', '轮数', '公网平均', '公网抖动', '异常率') `
                    -Align  @('Left', 'Right', 'Right', 'Right', 'Right') -Rows $dist
        if (@($accRows | Where-Object { ([string]$_."加速状态") -like '*路由模式*' }).Count -gt 0) {
            Write-C '      注意：上面「路由模式」那几行，公网延迟测的是「经隧道绕一圈再出去」，不是校园网出口；' 'Yellow'
            Write-C '            只有网关那一路还是真的（同网段直连，隧道管不着）。想要干净的校园网数据，先切回进程模式再采一轮做对照。' 'Yellow'
        }
        # 按「探测包实际走向」分组 —— 这一列是每轮实测的，不是靠加速模式猜的。
        # 它回答的是「这批数字到底测的是哪条链路」，也就是数据能不能用的问题。
        $pathRows = @($rows | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_."探测路径") })
        if ($pathRows.Count -gt 0) {
            $pd = @()
            foreach ($g in ($pathRows | Group-Object { [string]$_."探测路径" } | Sort-Object Name)) {
                $lat = @($g.Group | ForEach-Object { ToInt $_."公网_平均ms" })
                $jit = @($g.Group | ForEach-Object { ToInt $_."公网_抖动ms" })
                $bn  = @($g.Group | Where-Object { $_.'判定' -ne '正常' }).Count
                $pd += ,@(
                    [string]$g.Name,
                    [string]$g.Count,
                    ("{0}ms" -f [int](($lat | Measure-Object -Average).Average)),
                    ("{0}ms" -f [int](($jit | Measure-Object -Average).Average)),
                    ("{0}%"  -f [int](100 * $bn / $g.Count))
                )
            }
            Write-C "── 探测包实际走向 ──" 'Cyan'
            Write-Table -Header @('探测路径', '轮数', '公网平均', '公网抖动', '异常率') `
                        -Align  @('Left', 'Right', 'Right', 'Right', 'Right') -Rows $pd
            Write-C '      「隧道」＝这一轮 ping 的包进了加速隧道，测的是加速后的链路；「直连」＝走原链路。' 'DarkGray'
            Write-C '      分辨方法是每轮用 Find-NetRoute 实测出网接口，不是按「加速器是哪种模式」倒推。' 'DarkGray'
            $fake = @($pathRows | Where-Object { ([string]$_."加速状态") -like '加速中*' -and ([string]$_."探测路径") -eq '直连' })
            if ($fake.Count -gt 0) {
                Write-C ("      注意：有 {0} 轮显示「加速中」，但探测包其实走了直连 —— 那些轮次的数字是原链路，不是加速后的。" -f $fake.Count) 'Yellow'
            }
            # 隧道内「本地应答」检测 —— 隧道只会更慢，不会更快。
            # 若某轮走隧道却明显快于「直连且测到了」的基线，说明包没真的出去，
            # 多半是隧道里的本地代理替探测目标回了包。这类数字不进统计结论。
            $dirOk = @($pathRows | Where-Object { ([string]$_."探测路径") -eq '直连' -and ([string]$_."判定") -ne '无法探测' -and ((ToInt $_."公网_平均ms") -gt 0) })
            $tunNoResp = @($pathRows | Where-Object { ([string]$_."探测路径") -eq '隧道' -and ([string]$_."判定") -eq '无法探测' })
            if ($dirOk.Count -ge 10) {
                $baseMs = [double](($dirOk | ForEach-Object { ToInt $_."公网_平均ms" } | Measure-Object -Average).Average)
                if ($baseMs -gt 0) {
                    $tooFast = @($pathRows | Where-Object { ([string]$_."探测路径") -eq '隧道' -and ([string]$_."判定") -ne '无法探测' -and ((ToInt $_."公网_平均ms") -gt 0) -and ((ToInt $_."公网_平均ms") -lt ($baseMs * 0.6)) })
                    if ($tooFast.Count -gt 0) {
                        Write-C ("      注意：{0} 轮走隧道却比直连基线（{1}ms）快 40% 以上 —— 隧道不可能更快，" -f $tooFast.Count, [int]$baseMs) 'Yellow'
                        Write-C '            这些是隧道里的本地代理替探测目标回了包，测到的不是真实链路，别当数据用。' 'Yellow'
                        foreach ($r in @($tooFast | Select-Object -First 5)) {
                            Write-C ("            {0}  公网 {1}ms（直连基线 {2}ms）" -f $r.时间, (ToInt $r."公网_平均ms"), [int]$baseMs) 'DarkGray'
                        }
                    }
                }
            } else {
                Write-C '      隧道内本地应答检测：直连样本不足 10 轮，暂不判断（多采点直连再回来看）。' 'DarkGray'
            }
            if ($tunNoResp.Count -gt 0) {
                Write-C ("      另有 {0} 轮走隧道时完全测不到（ICMP 进隧道回不来）—— 那是「不知道」，不是「网络差」。" -f $tunNoResp.Count) 'DarkGray'
            }
        }
        Write-C '      带「进程模式 / 路由模式 / 未连接」的行是 11-27 之前用旧词表记的（那时还没分「厂商·传输方式·厂商模式」）。' 'DarkGray'
        Write-C '      要看能不能横着比，请看下面那张「是否加速」表 —— 那张已经把新旧词归并成同一套说法。' 'DarkGray'

        # 「是否加速」是跨厂商可比的：不管用哪家、有没有适配器，
        # 只要每轮能归到「加速中 / 未加速 / 不确定」，这两三行就能对照着看。
        $bucketRows = @()
        foreach ($r in $accRows) {
            $lb = [string]$r.'加速状态'
            $bk = '其他（旧数据）'
            if     ($lb -like '加速中*')                        { $bk = '加速中' }
            elseif ($lb -eq '未加速' -or $lb -eq '未连接')      { $bk = '未加速' }
            elseif ($lb -eq '不确定')                           { $bk = '不确定' }
            elseif ($lb -like '反代*')                         { $bk = '反代加速' }
elseif ($lb -like '已运行*')                      { $bk = '加速器在跑' }
            elseif ($lb -eq '进程模式' -or $lb -eq '路由模式')  { $bk = '加速中' }
            $bucketRows += [pscustomobject]@{ BK = $bk; R = $r }
        }
        Write-Host ""
        $bd = @()
        foreach ($g in ($bucketRows | Group-Object BK | Sort-Object Name)) {
            $lat   = @($g.Group | ForEach-Object { ToInt $_.R.'公网_平均ms' })
            $jit   = @($g.Group | ForEach-Object { ToInt $_.R.'公网_抖动ms' })
            $lossN = @($g.Group | Where-Object { (ToInt $_.R.'公网_丢包') -gt 0 }).Count
            $badN  = @($g.Group | Where-Object { $_.R.'判定' -ne '正常' }).Count
            $bd += ,@(
                [string]$g.Name,
                [string]$g.Count,
                ("{0}ms" -f [int](($lat | Measure-Object -Average).Average)),
                ("{0}ms" -f [int](($jit | Measure-Object -Average).Average)),
                ("{0}%"  -f [int](100 * $lossN / $g.Count)),
                ("{0}%"  -f [int](100 * $badN  / $g.Count))
            )
        }
        Write-Table -Header @('是否加速', '轮数', '公网平均', '公网抖动', '有丢包', '异常率') `
                    -Align  @('Left', 'Right', 'Right', 'Right', 'Right', 'Right') -Rows $bd
        Write-Host ""

        $nodeRows = @($accRows | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_."加速节点") })
        if ($nodeRows.Count -gt 0) {
            $nd = @()
            foreach ($g in ($nodeRows | Group-Object { [string]$_."加速节点" } | Sort-Object { $_.Count } -Descending)) {
                $lat  = @($g.Group | ForEach-Object { ToInt $_."公网_平均ms" })
                $badN = @($g.Group | Where-Object { $_.'判定' -ne '正常' }).Count
                $nd += ,@(
                    [string]$g.Name,
                    [string]$g.Count,
                    ("{0}ms" -f [int](($lat | Measure-Object -Average).Average)),
                    ("{0}%"  -f [int](100 * $badN / $g.Count))
                )
            }
            Write-Host ""
            Write-Table -Header @('加速节点', '轮数', '公网平均', '异常率') `
                        -Align  @('Left', 'Right', 'Right', 'Right') -Rows $nd
            Write-Host ""
        }

        # ---- 按区服分组：同一家同一个节点，换「港服 / 校园网专用」这种场景档到底有没有区别 ----
        # 区服是加速器自己划分的场景（迅雷日志里的 game_area_name），以前只显示在屏幕上、
        # 没落进 CSV，所以想对比时根本分不出来 —— 2026-11-27 补成第 19 列。
        $regRows = @($accRows | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_."区服") })
        if ($regRows.Count -gt 0) {
            $rd = @()
            foreach ($g in ($regRows | Group-Object { [string]$_."区服" } | Sort-Object { $_.Count } -Descending)) {
                $lat   = @($g.Group | ForEach-Object { ToInt $_."公网_平均ms" })
                $jit   = @($g.Group | ForEach-Object { ToInt $_."公网_抖动ms" })
                $lossN = @($g.Group | Where-Object { (ToInt $_."公网_丢包") -gt 0 }).Count
                $badN  = @($g.Group | Where-Object { $_.'判定' -ne '正常' }).Count
                $rd += ,@(
                    $kd4,
                    [string]$g.Count,
                    ("{0}ms" -f [int](($lat | Measure-Object -Average).Average)),
                    ("{0}ms" -f [int](($jit | Measure-Object -Average).Average)),
                    ("{0}%"  -f [int](100 * $lossN / $g.Count)),
                    ("{0}%"  -f [int](100 * $badN  / $g.Count))
                )
            }
            Write-Host ""
            Write-Table -Header @('区服', '轮数', '公网平均', '公网抖动', '有丢包', '异常率') `
                        -Align  @('Left', 'Right', 'Right', 'Right', 'Right', 'Right') -Rows $rd
            Write-C '      区服是加速器自己划分的场景档（如 港服 / 校园网专用），同一家换区服未必换节点。' 'DarkGray'
            Write-C '      三张表别混着看：这里按「区服」（它自己划的场景档），上一张按「节点」（它卖的线路名），下面那张按「中继 IP」（我这边看到它实际落在哪）。旧行没这一列，不显示。' 'DarkGray'
            Write-Host ""
        }

        # ---- 推断节点：中继在哪（不是出口 IP） ----
        # 每轮可能挂多个中继 IP；CSV 的「节点归属」列存的是 ip=归属地 的映射，
        # 报告直接读它，所以不联网也能显示「当时保存的」推断结果。
        # ---- 推断节点：中继在哪（不是出口 IP） ----
        # 一轮可能同时连好几个中继，所以这里先「按单个 IP 摊平」再分组 ——
        # 直接把「多个 IP 拼成的一串」当分组键，表格会被撑得看不清。
        $relayRows = @($accRows | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_."节点推断") -or -not [string]::IsNullOrWhiteSpace([string]$_."节点IP") })
        if ($relayRows.Count -gt 0) {
            $ipPlace = @{}
            foreach ($r0 in $relayRows) {
                if (-not $r0.PSObject.Properties['节点归属']) { continue }
                $mc = [string]$r0."节点归属"
                if ([string]::IsNullOrWhiteSpace($mc)) { continue }
                foreach ($pr0 in ($mc -split '；')) {
                    $kv = $pr0 -split '=', 2
                    if ($kv.Count -eq 2 -and $kv[0].Trim()) { $ipPlace[$kv[0].Trim()] = $kv[1].Trim() }
                }
            }

            # 逐 IP 的进程映射（CSV「节点进程」列，ip=进程名）
            $ipProc = @{}
            foreach ($r0 in $relayRows) {
                if (-not $r0.PSObject.Properties['节点进程']) { continue }
                $mp = [string]$r0.'节点进程'
                if ([string]::IsNullOrWhiteSpace($mp)) { continue }
                foreach ($pr0 in ($mp -split '；')) {
                    $kv = $pr0 -split '=', 2
                    if ($kv.Count -eq 2 -and $kv[0].Trim()) { $ipProc[$kv[0].Trim()] = $kv[1].Trim() }
                }
            }

            # 摊平成「一行一个 IP」的中间表
            $flat = @()
            $noIpCnt = 0
            $noIpBad = 0
            $noIpLat = @()
            foreach ($r1 in $relayRows) {
                $lat1 = ToInt $r1."公网_平均ms"
                $bad1 = ([string]$r1.'判定' -ne '正常')
                $sum1 = [string]$r1."节点推断"
                $ipCell = ''
                if ($r1.PSObject.Properties['节点IP']) { $ipCell = [string]$r1."节点IP" }
                $ips1 = @(([string]$ipCell) -split '、' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
                if ($ips1.Count -eq 0) {
                    $noIpCnt++
                    if ($bad1) { $noIpBad++ }
                    $noIpLat += $lat1
                    continue
                }
                foreach ($ip2 in $ips1) {
                    $pl2 = ''
                    if ($ipPlace.ContainsKey($ip2)) { $pl2 = [string]$ipPlace[$ip2] }
                    elseif (-not [string]::IsNullOrWhiteSpace($sum1)) { $pl2 = $sum1 }
                    else { $pl2 = '未记录' }
                    $pc2 = ''
                    if ($ipProc.ContainsKey($ip2)) { $pc2 = [string]$ipProc[$ip2] }
                    $flat += [pscustomobject]@{ Ip = $ip2; Proc = $pc2; Place = $pl2; Lat = $lat1; Bad = $bad1 }
                }
            }

            $rd = @()
            foreach ($g in ($flat | Group-Object Ip | Sort-Object { $_.Count } -Descending)) {
                $gl = @($g.Group | ForEach-Object { $_.Lat })
                $gb = @($g.Group | Where-Object { $_.Bad }).Count
                $pl3 = (@($g.Group | ForEach-Object { [string]$_.Place } | Select-Object -Unique) -join '、')
                $pr4 = ((@($g.Group | ForEach-Object { [string]$_.Proc } | Where-Object { $_ } | Select-Object -Unique)) -join '、')
                if (-not $pr4) { $pr4 = '—（旧行没记进程）' }
                $kd4 = '游戏'
                if ($pr4 -like '—*') { $kd4 = '—' } elseif ($pr4 -notmatch $RelayProcHints) { $kd4 = '加速器自身' }
                $rd += ,@(
                    [string]$g.Name,
                    $pr4,
                    $kd4,
                    $pl3,
                    [string]$g.Count,
                    ("{0}ms" -f [int](($gl | Measure-Object -Average).Average)),
                    ("{0}%"  -f [int](100 * $gb / $g.Count))
                )
            }
            if ($noIpCnt -gt 0) {
                $rd += ,@(
                    '（旧行，没记 IP）',
                    '—',
                    '—',
                    '—',
                    [string]$noIpCnt,
                    ("{0}ms" -f [int](($noIpLat | Measure-Object -Average).Average)),
                    ("{0}%"  -f [int](100 * $noIpBad / $noIpCnt))
                )
            }

            Write-Host ""
            Write-Table -Header @('节点 IP', '进程', '类型', '推断节点', '轮数', '公网平均', '异常率') `
                        -Align  @('Left', 'Left', 'Left', 'Left', 'Right', 'Right', 'Right') -Rows $rd
            Write-C "  「节点 IP」是中继地址 —— 本机看到的原始事实，可以自己拿去 ipip.net / ipinfo.io 查。" 'DarkGray'
            Write-C "  「推断节点」是按 IP 库推断的归属地（来源 ip-api.com，按「谁拿了这个 IP 段」推到城市），不是加速器给的。" 'DarkGray'
            Write-C "  它说明中继在哪，不等于你的出口 IP；CDN / 云机房 IP 常被标成机房所在地，城市可能偏 —— 那是 IP 库的误差。" 'DarkGray'
            Write-C "  只对 TCP 有效：Apex / CS2 这类纯 UDP 的游戏本体看不到，能看到的是 Steam 客户端或加速器自己的连接。" 'DarkGray'
            Write-C "  一轮可能同时连多个中继，所以「轮数」相加会大于总轮数，这不是重复采样。" 'DarkGray'
            Write-C "  只统计「游戏 / 平台进程」的对端；加速器自己的连接（控制通道 / 登录 / 埋点 / CDN）不计入。" 'DarkGray'
            Write-C "  2026-11-28 之前的行没做这个区分，把加速器自己的连接也算进去了，所以那些 IP 偏多 —— 老行按原样留着。" 'Yellow'
            $eg = @($accRows | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_."出口IP") })
            if ($eg.Count -gt 0) {
                $egList = @($eg | ForEach-Object { [string]$_."出口IP" } | Select-Object -Unique)
                Write-C ("  真实出口 IP：{0}   （对端看到的你的地址，来自加速器日志 / 适配器）" -f ($egList -join '、')) 'White'
            } else {
                Write-C "  真实出口 IP：无法获取 —— 加速器没写日志、日志被加密，或者当时没在加速。不是脚本漏采。" 'Yellow'
            }
            Write-Host ""
        }

        if (@($accRows | Group-Object { [string]$_."加速状态" }).Count -gt 1) {
            Write-C "  注意：这份数据跨了不止一种加速状态 —— 路由模式下脚本自己的包会被塞进隧道，进程模式是直连，两种数字不是一回事，别横着比。" 'DarkGray'
        }

        # ── 节点切换记录 ──
        # 换节点时体感往往立刻有变化，但 CSV 里只是一行节点名变了，翻起来不醒目。
        # 这里把「哪一轮从哪个节点切到哪个节点」单独列出来，并标出出口 IP 有没有跟着变。
        # 实测结论：换节点换的是境内到中转那一段线路，出口身份通常不变 —— 所以「出口变化」大多是「未变」。
        # 相邻两条相隔超过 10 分钟视为隔了一次重启，不算「切换」，只更新基准值不记录。
        if ($nodeRows.Count -gt 0) {
            $sw = @()
            $prevN  = ''
            $prevIp = ''
            $prevT  = $null
            foreach ($r in $nodeRows) {
                $n  = [string]$r.'加速节点'
                $ip = [string]$r.'出口IP'
                $t  = [string]$r.'时间'
                $curT = $null
                try { $curT = [datetime]::ParseExact($t, 'MM-dd HH:mm:ss', $null) } catch { $curT = $null }

                if ($prevN -ne '' -and $n -ne $prevN) {
                    $gapOk = $true
                    if ($null -ne $prevT -and $null -ne $curT) {
                        if (($curT - $prevT).TotalSeconds -gt 600) { $gapOk = $false }
                    }
                    if ($gapOk) {
                        $chg = '未变'
                        if ($prevIp -ne '' -and $ip -ne '' -and $ip -ne $prevIp) { $chg = '变了' }
                        $sw += ,@(
                            $t,
                            ("{0} → {1}" -f $prevN, $n),
                            [string]$r.'加速游戏',
                            $ip,
                            $chg
                        )
                    }
                }

                $prevN  = $n
                $prevIp = $ip
                $prevT  = $curT
            }

            if ($sw.Count -gt 0) {
                Write-Host ""
                Write-Table -Header @('时间', '节点变化', '游戏', '出口IP', '出口变化') `
                            -Align  @('Left', 'Left', 'Left', 'Left', 'Left') -Rows $sw
                $ipChg = @($sw | Where-Object { $_[4] -eq '变了' }).Count
                Write-C ("  共切换 {0} 次；其中出口 IP 跟着变的 {1} 次。" -f $sw.Count, $ipChg) 'DarkGray'
            }
        }

        Write-Host ""
    }

    # ── 按小时汇总 ──
    $stat = @{}
    foreach ($r in $rows) {
        $t = [string]$r.'时间'
        # 只放今天和昨天，且行首带日期 —— 两天同一个钟点挤在一格里，根本看不出是哪天。
        if ($t -notmatch '(\d{2}-\d{2}) (\d{2}):\d{2}:\d{2}$') { continue }
        $day  = $Matches[1]
        $hour = $Matches[2]
        if ($day -ne (Get-Date).ToString('MM-dd') -and $day -ne (Get-Date).AddDays(-1).ToString('MM-dd')) { continue }
        $key = ($day + ' ' + $hour)
        if (-not $stat.ContainsKey($key)) {
            $stat[$key] = @{ N = 0; Bad = 0; WanJ = 0; GwJ = 0; Loss = 0; WanMax = 0 }
        }
        $s = $stat[$key]
        $s.N++
        if ($r.'判定' -ne '正常') { $s.Bad++ }

        $v = ToInt $r.'公网_抖动ms'; if ($v -gt $s.WanJ)   { $s.WanJ   = $v }
        $v = ToInt $r.'网关_抖动ms'; if ($v -gt $s.GwJ)    { $s.GwJ    = $v }
        $v = ToInt $r.'公网_丢包';   if ($v -gt $s.Loss)   { $s.Loss   = $v }
        $v = ToInt $r.'公网峰值ms';  if ($v -gt $s.WanMax) { $s.WanMax = $v }
    }

    $hourRows   = @()
    $hourColors = @()
    foreach ($key in ($stat.Keys | Sort-Object)) {
        $s   = $stat[$key]
        $pct = if ($s.N -gt 0) { $s.Bad / $s.N } else { 0 }
        $peakShow = if ($s.WanMax -gt 0) { "$($s.WanMax)ms" } else { '—' }
        $hourRows += ,@(
            ($key + '时'),
            [string]$s.N,
            [string]$s.Bad,
            ('{0:P0}' -f $pct),
            $peakShow,
            "$($s.WanJ)ms",
            "$($s.Loss)%",
            "$($s.GwJ)ms"
        )
        if ($pct -ge 0.3) { $hourColors += 'Red' }
        elseif ($pct -gt 0) { $hourColors += 'Yellow' }
        else { $hourColors += 'Green' }
    }
    Write-Table -Header @('时段', '轮数', '异常', '异常率', '公网延迟峰', '公网抖动峰', '公网丢包峰', '网关抖动峰') `
                -Align  @('Left', 'Right', 'Right', 'Right', 'Right', 'Right', 'Right', 'Right') `
                -Rows   $hourRows -RowColors $hourColors
    Write-Host ""

    # ── 最差的 8 个时刻 ──
    # 打分只看公网：丢包最要命（×2），其次是抖动和峰值。
    # 不把网关抖动算进来 —— 那是对路由器 ICMP 限速的误读，会把排名搅乱。
    $ranked = @($rows | ForEach-Object {
        $loss = ToInt $_."公网_丢包"
        $jit  = ToInt $_."公网_抖动ms"
        $peak = ToInt $_."公网峰值ms"
        $avg  = ToInt $_."公网_平均ms"
        $gwj  = ToInt $_."网关_抖动ms"
        $peakShow = if ($peak -gt 0) { "$peak" + 'ms' } else { '—' }
        [pscustomobject]@{
            时间   = [string]$_."时间"
            判定   = [string]$_."判定"
            延迟   = "$avg" + 'ms'
            抖动   = "$jit" + 'ms'
            峰值   = $peakShow
            丢包   = "$loss" + '%'
            网关   = "$gwj" + 'ms'
            Score  = ($loss * 2) + $jit + $peak
        }
    } | Sort-Object -Property @{ Expression = 'Score'; Descending = $true }, @{ Expression = '时间'; Descending = $false } | Select-Object -First 8)

    $worstRows   = @()
    $worstColors = @()
    foreach ($x in $ranked) {
        $worstRows += ,@($x.时间, $x.判定, $x.延迟, $x.抖动, $x.峰值, $x.丢包, $x.网关)
        if ($x.判定 -eq '正常') { $worstColors += 'DarkGray' } else { $worstColors += 'Red' }
    }
    Write-Table -Header @('时间', '判定', '公网延迟', '公网抖动', '公网峰值', '丢包', '网关抖动') `
                -Align  @('Left', 'Left', 'Right', 'Right', 'Right', 'Right', 'Right') `
                -Rows   $worstRows -RowColors $worstColors
    Write-Host ""

    # ── 结论 ──
    Write-C "  ── 结论 ──" 'Cyan'

    $cAir  = (ToInt $counts['空口尖峰']) + (ToInt $counts['空口丢包']) + (ToInt $counts['空口拥塞']) + (ToInt $counts['空口延迟高']) + (ToInt $counts['WiFi空口异常'])
    $cExit = (ToInt $counts['出口抖动']) + (ToInt $counts['出口延迟高']) + (ToInt $counts['出口丢包']) + (ToInt $counts['出口拥塞'])
    $cMild = ToInt $counts['轻微抖动']
    $cCong = ToInt $counts['出口拥塞']

    if ($bad.Count -eq 0) {
        Write-C "  整段时间网络都很好。游戏卡的话，问题不在校园网。" 'Green'
    }
    elseif ($cAir -gt $cExit) {
        Write-C "  主要是 WiFi 空口在卡（网关和公网同时被打断）→ 信号、干扰或 AP 拥挤。" 'Red'
        Write-C "  对策：靠近 AP、避开金属遮挡、考虑电力猫或拉网线。" 'Gray'
    }
    elseif ($cExit -gt $cAir) {
        Write-C "  主要是出口侧在卡（网关没跟着卡）→ 换 WiFi 位置也救不了。" 'Red'
        Write-C "  对策：错峰、和室友协商、换出口（手机 5G / 提速包）。" 'Gray'
    }
    elseif ($cMild -gt 0 -and $bad.Count -eq $cMild) {
        Write-C "  只有轻微抖动，没有丢包也没有延迟抬升，属于正常波动。" 'Green'
    }
    else {
        Write-C "  空口和出口都有问题，交替出现。" 'Yellow'
    }

    if ($cCong -eq 0) {
        Write-C "  没有任何一轮达到「真正的出口拥塞」（平均延迟从未超过 80ms）。" 'Green'
    }

    # ── 覆盖范围提醒 ──
    # 这段很重要：没采到的时段不能当成「那些时段没问题」。
    $present = @($stat.Keys | ForEach-Object { ($_ -split ' ')[1] } | Sort-Object -Unique)
    $missing = @()
    foreach ($h in 0..23) {
        $hh = '{0:D2}' -f $h
        if ($present -notcontains $hh) { $missing += $hh }
    }
    if ($missing.Count -gt 0) {
        Write-C ("  未覆盖的时段：{0} 点 —— 这些时段没有数据，不能据此判断好不好。" -f ($missing -join '、')) 'DarkGray'
    }
    else {
        Write-C "  24 小时都有数据，覆盖完整。" 'DarkGray'
    }
    Write-Host ""

    # ── 判定词说明 ──
    # 放在最末尾当附录：第一次看不懂的人会自己翻到这里。
    Write-C "  ── 判定词说明 ──" 'Cyan'
    Write-C "  空口：电脑网卡 <-> 宿舍 AP 之间那一段无线链路（网关就是那台 AP，等于只测这一跳）。" 'Gray'
    Write-Host ""
    Write-C "  空口尖峰    抖动 >60ms 且网关/公网同一时刻一起变慢，但基本没丢包 —— 秒级卡顿，会自己好。" 'Gray'
    Write-C "  空口丢包    同一轮两侧都丢包 —— 真掉包要重传，游戏里表现为瞬移、打不中。" 'Gray'
    Write-C "  空口拥塞    公网延迟 >80ms 且丢 ≥10%，网关也 ≥60ms 或丢 ≥10% —— 持续堵死，整局发飘。" 'Gray'
    Write-C "  空口延迟高  延迟 >80ms、网关也跟着高，但丢包不多 —— 排队久，画面还是连续的。" 'Gray'
    Write-C "  出口丢包    网关正常、只有公网丢了 ≥10%，但延迟不高 —— 出口掉了几个包，换 WiFi 位置没用。" 'Gray'
    Write-C "  出口拥塞    网关正常、公网延迟 >80ms 且丢 ≥10% —— 出口是真的堵了。" 'Gray'
    Write-C "  出口延迟高  网关正常、只有公网延迟 >80ms —— 运营商或更远。" 'Gray'
    Write-C "  出口抖动    网关正常、只有公网抖动 >60ms —— 出门那段线路不稳。" 'Gray'
    Write-C "  轻微抖动    抖动 25~60ms 且丢包 ≤5% —— 无线本来就会有一点，不用管。" 'Gray'
    Write-C "              丢 1 个包（5%）不算异常：20 个包里偶发丢 1 个是 WiFi 的常态噪声。" 'DarkGray'
    Write-C "  正常        抖动 ≤25ms 且零丢包。" 'Gray'
    Write-C "  无法探测    20 个包一个都没回来 —— 目标屏蔽 ICMP，或者彻底断网。" 'Gray'
    Write-C "  旧数据里还会看到两个旧词：WiFi空口异常（旧版把空口尖峰和空口丢包合成一个，分不出来）、" 'DarkGray'
    Write-C "  以及加速状态列的 进程模式 / 路由模式 / 未连接（新版对应 加速中 / 未加速）。不是错了，是当时还没有新规则。" 'DarkGray'
    Write-Host ""
    Write-C "  阈值是经验值：80ms 是人开始明显感觉到的门槛；网关用 60ms 是因为 AP 偶尔会对发给自己的" 'DarkGray'
    Write-C "  ping 限速，那种情况只抬抖动、不会同时抬延迟和丢包 —— 两个都超才算真堵在最后一跳。" 'DarkGray'
    Write-Host ""
}

function Invoke-Loop {
    Initialize-LogCsv
    $gw    = Resolve-Gateway
    # 开机自启比网络就绪还早 20～40 秒是常态：那时默认网关还没下发，第一个 ping 就会抛异常，
    # 整个后台进程会跟着死掉（实测 2026-11-28 23:19:37 自启后一行数据都没有）。
    # 所以先等一等网络，等到「有网关」或者「公网能 ping 通」再开始采样；最多等 180 秒。
    if (-not $gw) {
        $deadline = (Get-Date).AddSeconds(180)
        $said = $false
        $probe = New-Object System.Net.NetworkInformation.Ping
        try {
            while ((Get-Date) -lt $deadline) {
                if (-not $said) {
                    Write-RunLog '还取不到默认网关（多半是刚开机、网络没起来），先等网络就绪，最多等 180 秒'
                    $said = $true
                }
                Start-Sleep -Seconds 3
                $gw = Resolve-Gateway
                if ($gw) { break }
                $ok = $false
                try { $ok = ($probe.Send($script:TargetIp, 1200).Status -eq 'Success') } catch { $null = $_ }
                if ($ok) { break }
            }
        }
        finally { $probe.Dispose() }
        if ($gw) { Write-RunLog ('网络已就绪，默认网关=' + $gw) }
        else     { Write-RunLog '等了 180 秒仍然取不到网关，先只测公网继续跑' }
    }
    $hasGw = -not [string]::IsNullOrWhiteSpace($gw)
    $gwShow = if ($hasGw) { $gw } else { '（没取到，本轮只测公网）' }

    Write-RunLog "开始采样：PID=$PID  网关=$gwShow  目标=$($script:TargetIp)  每轮 ${PacketCount} 包×${GapMs}ms  轮间隔 ${IntervalSec}s  数据=$LogCsv"

    $failStreak = 0
    while ($true) {
        # 任何单轮故障都不能让整体监控退出 —— 这是无人值守的后台进程，
        # 悄悄死掉比记歪一行数据糟糕得多。出错就记一笔、歇 5 秒、下一轮接着来。
        try {
            $time = Get-Date -Format 'MM-dd HH:mm:ss'

            $pair = Measure-Pair -Gateway $gw -WanIp $script:TargetIp -Count $PacketCount -GapMs $GapMs -TimeoutMs $TimeoutMs

            $gwAvg = ''; $gwJit = ''; $gwLoss = ''; $gwPeak = ''
            if ($hasGw) {
                $gwAvg  = $pair.Gw.Avg
                $gwJit  = $pair.Gw.Jitter
                $gwLoss = $pair.Gw.Loss
                $gwPeak = $pair.Gw.Max
            }

            $syncFlag = ''
            if ($hasGw) { $syncFlag = if ($pair.Correlated) { '是' } else { '否' } }

            $verdict = Get-Verdict -Wan $pair.Wan -Gw $pair.Gw -HasGateway $hasGw -Correlated $pair.Correlated

            Initialize-RoundSnapshot
            $acc = Get-AccelState

            # 这一轮的探测包到底走了哪条路：直接取 Get-AccelState 里 Find-NetRoute 的实测结果，
            # 不额外发请求，也不靠「它是路由模式」倒推。
            $probePath = ''
            if     ($acc.ProbeVia -like '加速隧道*') { $probePath = '隧道' }
            elseif ($acc.ProbeVia -like '直连*')     { $probePath = '直连' }

            $line = '{0},{1},{2},{3},{4},{5},{6},{7},{8},{9},{10},{11},{12},{13},{14},{15},{16},{17},{18},{19},{20}' -f `
                $time, $gwAvg, $gwJit, $gwLoss, $gwPeak,
                $pair.Wan.Avg, $pair.Wan.Jitter, $pair.Wan.Loss, $pair.Wan.Max,
                $syncFlag, $verdict,
                ($acc.Label -replace ',', '、'),
                ($acc.Game -replace ',', '、'),
                ($acc.Node -replace ',', '、'),
                ($acc.EgressIp -replace ',', '、'),
                ($acc.RelayText -replace ',', '、'),
                ($acc.RelayIp -replace ',', '、'),
                ($acc.RelayMap -replace ',', '、'),
                ($acc.Region -replace ',', '、'),
                ($acc.RelayProc -replace ',', '、'),
                $probePath

            [System.IO.File]::AppendAllText($LogCsv, $line + "`r`n", $Utf8NoBom)
            $failStreak = 0
        }
        catch {
            # 连续失败时不要把日志刷爆，但也不能像以前那样只记一次就静默 ——
            # 「不知道什么时候停的」就是这么来的。前 3 次全记，之后每 12 次记一条。
            $failStreak++
            if ($failStreak -le 3 -or ($failStreak % 12) -eq 0) {
                Write-RunLog "第 $failStreak 轮连续出错，已跳过继续：$($_.Exception.Message)"
            }
            Start-Sleep -Seconds 5
        }

        Start-Sleep -Seconds $IntervalSec
    }
}

# ────────────────  报告快照：停止时自动存档 + 历史回看  ────────────────
#
# 为什么用「临时替换 Write-Host」这种土办法：
#   报告的输出散在 Show-Report 和 Write-Table 里几十处，全改成「先拼字符串再输出」既费事又容易漏。
#   在脚本作用域里定义一个同名函数，就能把这段时间内所有 Write-Host 拦下来顺手存一份；
#   捕获关掉后原样透传，屏幕上的显示一点变化都没有。
#
# 存档的只是「报告」，不复制 CSV —— 报告本来就是从 CSV 算出来的，存一份就够回看了。
$HistoryDir = Join-Path $ScriptBase '历史报告'
$script:CaptureOn    = $false
$script:CaptureQuiet = $false     # 为真时抓住内容但不打屏（存档用，避免按 [2] 刷一整屏）
$script:CaptureLines = New-Object 'System.Collections.Generic.List[string]'

function Write-Host {
    # 分析器会报「覆盖了内置 cmdlet」，这是故意的：
    # 报告的输出散在几十处，只有临时接管 Write-Host 才能零改动抓到全部内容。
    # 捕获关掉后原样透传给真正的 cmdlet，行为不变。
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSAvoidOverwritingBuiltInCmdlets', '', Justification = '报告快照需要临时接管 Write-Host；捕获关闭后原样透传。')]
    [CmdletBinding()]
    param(
        [Parameter(Position = 0, ValueFromPipeline = $true)][object]$Object,
        [switch]$NoNewline,
        [object]$Separator,
        [object]$ForegroundColor,
        [object]$BackgroundColor
    )
    process {
        if ($script:CaptureOn) {
            $sep = if ($null -ne $Separator) { [string]$Separator } else { ' ' }
            if ($null -eq $Object) { $text = '' }
            elseif ($Object -is [array]) { $text = (($Object | ForEach-Object { [string]$_ }) -join $sep) }
            else { $text = [string]$Object }

            if ($NoNewline) {
                if ($script:CaptureLines.Count -eq 0) { $script:CaptureLines.Add($text) }
                else { $script:CaptureLines[$script:CaptureLines.Count - 1] += $text }
            }
            else { $script:CaptureLines.Add($text) }
        }
        if ($script:CaptureOn -and $script:CaptureQuiet) { return }
        $ap = @{}
        foreach ($k in $PSBoundParameters.Keys) {
            if ($null -ne $PSBoundParameters[$k]) { $ap[$k] = $PSBoundParameters[$k] }
        }
        Microsoft.PowerShell.Utility\Write-Host @ap
    }
}

function Get-CsvRowCount {
    if (-not (Test-Path -LiteralPath $LogCsv)) { return 0 }
    try {
        $n = @(Get-Content -LiteralPath $LogCsv -ErrorAction Stop).Count
        if ($n -le 1) { return 0 }
        return ($n - 1)
    }
    catch { return 0 }
}

# 把当前报告渲染成文本存进 历史报告\，返回文件路径（失败返回 $null）。
function Save-ReportSnapshot {
    param([string]$Reason = '手动停止')

    try {
        if (-not (Test-Path -LiteralPath $HistoryDir)) {
            $null = New-Item -ItemType Directory -Path $HistoryDir -Force -ErrorAction Stop
        }
    }
    catch {
        Write-RunLog ('历史报告目录建不了：{0}' -f $_.Exception.Message)
        return $null
    }

    $stamp = Get-Date -Format 'yyyy-MM-dd_HHmmss'
    $file  = Join-Path $HistoryDir ('报告_{0}.txt' -f $stamp)
    $k = 2
    while (Test-Path -LiteralPath $file) {
        $file = Join-Path $HistoryDir ('报告_{0}_{1}.txt' -f $stamp, $k)
        $k++
    }

    $script:CaptureLines = New-Object 'System.Collections.Generic.List[string]'
    $script:CaptureOn    = $true
    $script:CaptureQuiet = $true
    try { Show-Report }
    catch { $script:CaptureLines.Add('（生成报告时出错：' + $_.Exception.Message + '）') }
    finally {
        $script:CaptureOn    = $false
        $script:CaptureQuiet = $false
    }

    $body = @()
    $body += '=========================================================='
    $body += '  校园网质量监控 -- 分析报告快照'
    $body += ('  生成时间：{0}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))
    $body += ('  触发原因：{0}' -f $Reason)
    $body += ('  数据文件：{0}' -f $LogCsv)
    $body += ('  累计轮数：{0}' -f (Get-CsvRowCount))
    $body += ('  探测目标：{0}' -f $(if ($script:TargetIp) { $script:TargetIp } else { '（未定）' }))
    $body += '=========================================================='
    $body += ''
    $body += $script:CaptureLines
    $body += ''
    $body += '----------------------------------------------------------'
    $body += ('  以上内容由脚本在「{0}」时自动保存，用来回看历史。' -f $Reason)

    try {
        [System.IO.File]::WriteAllLines($file, [string[]]$body, (New-Object System.Text.UTF8Encoding($true)))
        Write-RunLog ('报告快照已保存：{0}' -f $file)
        return $file
    }
    catch {
        Write-RunLog ('报告快照保存失败：{0}' -f $_.Exception.Message)
        return $null
    }
}

# 列出历史报告，输入编号看全文。直接用菜单 [7] 即可。
function Show-History {
    param([int]$Index = 0)

    $files = @()
    if (Test-Path -LiteralPath $HistoryDir) {
        $files = @(Get-ChildItem -LiteralPath $HistoryDir -Filter '报告_*.txt' -File -ErrorAction SilentlyContinue |
                   Sort-Object LastWriteTime -Descending)
    }

    Write-Host ""
    if ($files.Count -eq 0) {
        Write-C "  还没有历史报告。" 'Yellow'
        Write-C "  在菜单里按 [2] 停止监控时，脚本会自动把当时的分析报告存成文本文档。" 'Gray'
        Write-C ("  存放位置：{0}" -f $HistoryDir) 'Gray'
        Write-C ""
        return
    }

    Write-C ("  历史报告：共 {0} 份（最新在最上）" -f $files.Count) 'Cyan'
    Write-C ("  目录：{0}" -f $HistoryDir) 'DarkGray'
    Write-C "  标「旧版格式」的是老脚本打出来的快照，内容不会自动更新；想看新格式就按 [4] 重新生成一份。" 'DarkGray'
    Write-Host ""

    $show = $files
    if ($show.Count -gt 20) {
        $show = @($show[0..19])
        Write-C ("  只列最近 20 份；更早的请直接去目录里看。" ) 'DarkGray'
        Write-Host ""
    }

    # 历史报告是「当时那版脚本」打出来的快照，格式不会自己变。
    # 这里拿文件时间跟脚本修改时间比：早于脚本的标出来，免得以为是新格式没生效。
    $scriptTime = $null
    try { $scriptTime = (Get-Item -LiteralPath $PSCommandPath -ErrorAction Stop).LastWriteTime } catch { $scriptTime = $null }

    $i = 1
    foreach ($f in $show) {
        $sizeKb = [math]::Round($f.Length / 1KB, 1)
        $fmtTag = ''
        if ($scriptTime -and $f.LastWriteTime -lt $scriptTime) { $fmtTag = '   旧版格式' }
        Write-Host ('  [{0,2}]  {1}   {2,7} KB   {3}{4}' -f $i, $f.Name, $sizeKb, $f.LastWriteTime.ToString('MM-dd HH:mm:ss'), $fmtTag)
        $i++
    }
    Write-Host ""

    $pick = 0
    if ($Index -gt 0) { $pick = $Index }
    else {
        $ans = Read-Host ("  输入编号看全文（1-{0}），直接回车返回" -f $show.Count)
        if ([string]::IsNullOrWhiteSpace($ans)) { return }
        if (-not [int]::TryParse($ans.Trim(), [ref]$pick)) {
            Write-C "  没看懂这个编号，返回。" 'Yellow'
            return
        }
    }
    if ($pick -lt 1 -or $pick -gt $show.Count) {
        Write-C "  编号超出范围，返回。" 'Yellow'
        return
    }

    $target = $show[$pick - 1]
    Write-Host ""
    Write-C ("  ======== {0} ========" -f $target.Name) 'Cyan'
    if ($scriptTime -and $target.LastWriteTime -lt $scriptTime) {
        Write-C "  注意：这份是旧版格式的快照（生成于脚本更新之前），里面没有后来新加的表格与说明。" 'Yellow'
    }
    Write-Host ""
    try {
        Get-Content -LiteralPath $target.FullName -Encoding UTF8 -ErrorAction Stop |
            ForEach-Object { Write-Host $_ }
    }
    catch {
        Write-C ("  这份文件读不出来：{0}" -f $_.Exception.Message) 'Red'
    }
    Write-Host ""
    Write-C "  ======== 全文结束 ========" 'DarkGray'
    Write-Host ""
}
# ─────────────────────────────  分发  ─────────────────────────────

# 探测目标如果是「自动挑」的，在真正干活前先定下来（只做一次，之后缓存在 $script:TargetIp）
if ($Action -ne 'Stop') { $null = Resolve-Target }

switch ($Action) {
    'Start'  { Start-Monitor }
    'Stop'   { Stop-Monitor }
    'Status' { Show-Status }
    'Report' { Show-Report }
    'Detect' { Show-AccelProbe }
    'History' { Show-History }
    'Autostart' { Show-Autostart }
    'Ensure' { Invoke-Ensure }
    'Run'    {
            # 开机自启走的是 -Action Run，没有 Start-Monitor 替它写 PID；自己写一份，[2] 才停得掉。
            Write-RunLog ('{0} {1} 启动（作者：{2}）：PID={3}  引擎={4}' -f $AppName, $AppVersion, $AppAuthor, $PID, $PSVersionTable.PSVersion.ToString())
            try { Set-Content -Path $PidFile -Value $PID -Encoding ASCII -ErrorAction Stop } catch { $null = $_ }
        try {
            Invoke-Loop
        }
        catch {
            Write-RunLog "采样循环异常退出：$($_.Exception.Message)"
        }
        finally {
            Write-RunLog "采样循环结束（PID=$PID）"
            # 正常被 Stop 杀掉时走不到这里（强杀不进 finally），只有异常退出才会到，
            # 所以不会和 Stop 那条路径重复存档。
            $null = Save-ReportSnapshot -Reason '采样循环自行结束'
        }
    }
    'Toggle' {
        if (Get-MonitorPid) { Stop-Monitor } else { Start-Monitor }
    }
}

# =====================================================================
#  加速器日志采集器
#  作者：冬月 & DSH
#
#  用途：给「加速器适配」找证据。
#        各家加速器只在自己「真的加速过一次」之后，才会在日志里写下
#        游戏名 / 节点 / 服务器 / 出口 IP —— 光安装是写不出来的。
#        所以这个脚本守在旁边，把 13 个加速器日志里新长出来的每一行
#        原样抓下来，攒成一个文件，之后就能照它写 .ini 适配器。
#
#  用法：双击 采集加速器日志.bat，或者
#          powershell -NoProfile -ExecutionPolicy Bypass -File 采集加速器日志.ps1
#        然后去逐个开加速器、加速同一个游戏、停掉。
#        采完关窗口即可，结果在 日志采样\ 目录。
# =====================================================================

param(
    [string]$Root        = '',      # 留空 = 按「加速器适配」里的进程名自动推测安装根
    [int]   $IntervalSec = 2,
    [int]   $Minutes     = 0
)

$ErrorActionPreference = 'SilentlyContinue'
$ScriptBase = Split-Path -Parent $MyInvocation.MyCommand.Path
$OutDir     = Join-Path $ScriptBase '日志采样'
$Stamp      = Get-Date -Format 'yyyyMMdd_HHmmss'
$OutFile    = Join-Path $OutDir ('采集_' + $Stamp + '.log')

if (-not (Test-Path $OutDir)) { New-Item -ItemType Directory -Path $OutDir -Force | Out-Null }

# ---- 安装根：留空时按「加速器适配」里的进程名自动推测，不在代码里写死任何本机路径 ----
if ([string]::IsNullOrWhiteSpace($Root)) {
    $adapterDir = Join-Path $ScriptBase '加速器适配'
    $dirs = @()
    if (Test-Path -LiteralPath $adapterDir) {
        foreach ($ini in @(Get-ChildItem -LiteralPath $adapterDir -Filter *.ini -File -ErrorAction SilentlyContinue)) {
            $txt = Get-Content -LiteralPath $ini.FullName -Raw -ErrorAction SilentlyContinue
            if ($txt -match '(?im)^\s*process\s*=\s*(.+)$') {
                foreach ($nm in ($Matches[1] -split '\|')) {
                    $nmBase = [System.IO.Path]::GetFileNameWithoutExtension($nm.Trim())
                    if (-not $nmBase) { continue }
                    foreach ($proc in @(Get-Process -Name $nmBase -ErrorAction SilentlyContinue)) {
                        if ($proc.Path) { $dirs += (Split-Path -Parent $proc.Path) }
                    }
                }
            }
        }
    }
    $dirs = @($dirs | Sort-Object -Unique)
    if ($dirs.Count -gt 0) {
        # 取所有 exe 所在目录的公共父路径当「安装根」
        $parts = @()
        foreach ($d in $dirs) { $parts += ,@($d -split '\\') }
        $minLen = ($parts | ForEach-Object { $_.Count } | Measure-Object -Minimum).Minimum
        $common = @()
        for ($i = 0; $i -lt $minLen; $i++) {
            $seg = $parts[0][$i]; $same = $true
            foreach ($pp in $parts) { if ($pp[$i] -ne $seg) { $same = $false; break } }
            if (-not $same) { break }
            $common += $seg
        }
        if ($common.Count -gt 1) { $Root = ($common -join '\') }
    }
}

if ([string]::IsNullOrWhiteSpace($Root) -or -not (Test-Path -LiteralPath $Root)) {
    Write-Host ''
    Write-Host '  找不到加速器安装根。请先打开一次任一家加速器（让脚本能看到它的进程），或者手动指定：' -ForegroundColor Yellow
    Write-Host '    powershell -NoProfile -ExecutionPolicy Bypass -File 采集加速器日志.ps1 -Root "你的加速器安装目录"' -ForegroundColor Yellow
    Write-Host ''
    return
}

# 日志可能是 UTF-8 也可能是 GBK，先按 UTF-8 解，出现替换符再退回 GBK
function Convert-LogChunk {
    param([byte[]]$Bytes)
    if (-not $Bytes -or $Bytes.Length -eq 0) { return '' }
    $s = [System.Text.Encoding]::UTF8.GetString($Bytes)
    if ($s -match [char]0xFFFD) {
        $s = [System.Text.Encoding]::GetEncoding(936).GetString($Bytes)
    }
    return $s
}

# 从 $From 位置往后读新增内容；返回文本和新位置
function Read-Appended {
    param([string]$Path, [long]$From)
    $fs = $null
    try {
        $fs = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open,
                                     [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
        $len = $fs.Length
        if ($len -lt $From) { return @{ Text = ''; Pos = 0; Reset = $true } }   # 被截断/重写
        if ($len -eq $From) { return @{ Text = ''; Pos = $len; Reset = $false } }
        [void]$fs.Seek($From, [System.IO.SeekOrigin]::Begin)
        $buf = New-Object byte[] ($len - $From)
        $n = $fs.Read($buf, 0, $buf.Length)
        if ($n -le 0) { return @{ Text = ''; Pos = $From; Reset = $false } }
        return @{ Text = (Convert-LogChunk -Bytes $buf[0..($n - 1)]); Pos = $len; Reset = $false }
    }
    catch { return @{ Text = ''; Pos = $From; Reset = $false } }
    finally { if ($fs) { $fs.Dispose() } }
}

function Write-Out {
    param([string]$Vendor, [string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return }
    $t = (Get-Date).ToString('HH:mm:ss.fff')
    foreach ($line in ($Text -split "`r?`n")) {
        if ([string]::IsNullOrWhiteSpace($line)) { continue }
        [void][System.IO.File]::AppendAllText($OutFile,
            ('[{0}][{1}] {2}' -f $t, $Vendor, $line.TrimEnd()) + "`r`n",
            (New-Object System.Text.UTF8Encoding($true)))
    }
}

# 目录名 → 显示名（认不出就原样用目录名）
$NameMap = @{
    'ak' = 'AK'; 'alien' = '外星仔'; 'biubiu' = 'biubiu'; 'glacc' = '给梨'
    'leigod' = '雷神'; 'QY' = '奇游'; 'TT' = 'TT语音'; 'UU' = 'UU'
    'xianniu' = '鲜牛'; 'xiaoheihe' = '小黑盒'; 'xunlei' = '迅雷'
    'xunyou' = '迅游'; 'YBB' = '游帮帮'
}

# 建立初始快照：只看「从现在往后」长出来的内容
$track = @{}
function Update-Tracked {
    $found = @(Get-ChildItem $Root -Recurse -Depth 4 -File -Filter *.log -ErrorAction SilentlyContinue)
    foreach ($f in $found) {
        if ($track.ContainsKey($f.FullName)) { continue }
        $rel   = $f.FullName.Substring($Root.Length).TrimStart('\')
        $top   = ($rel -split '\\')[0]
        $label = if ($NameMap.ContainsKey($top)) { $NameMap[$top] } else { $top }
        $track[$f.FullName] = [pscustomobject]@{ Label = $label; Pos = [long]$f.Length; Path = $f.FullName }
        Write-Out $label ('—— 开始跟踪：' + $rel + '（当前已有 ' + $f.Length + ' 字节，只看之后新增）')
    }
}

Update-Tracked

Write-Host ''
Write-Host '  ================ 加速器日志采集 ================' -ForegroundColor Cyan
Write-Host ('  跟踪目录 : {0}' -f $Root)
Write-Host ('  已跟踪   : {0} 个日志文件' -f $track.Count)
Write-Host ('  输出     : {0}' -f $OutFile)
Write-Host ''
Write-Host '  接下来请：打开一个加速器 → 加速一个游戏 → 等 20 秒 → 停止' -ForegroundColor Yellow
Write-Host '            每换一个加速器，这里会自动记下它的新日志。' -ForegroundColor Yellow
Write-Host '  采完按 Ctrl+C 或直接关窗口。' -ForegroundColor DarkGray
Write-Host ''

$deadline = $null
if ($Minutes -gt 0) { $deadline = (Get-Date).AddMinutes($Minutes) }

# 网卡 Up 集合变化也是证据（能看出这家是 TUN 型还是进程型）
$lastAdp = ''
$lastHosts = 0
$poll = 0
$total = 0

while ($true) {
    if ($deadline -and (Get-Date) -gt $deadline) { break }

    $poll++
    if ($poll % 5 -eq 1) { Update-Tracked }

    foreach ($k in @($track.Keys)) {
        $item = $track[$k]
        $r = Read-Appended -Path $item.Path -From $item.Pos
        if ($r.Reset) { Write-Out $item.Label '—— 日志被重写/轮转，从 0 重新读' }
        if ($r.Text) {
            Write-Out $item.Label $r.Text
            $total++
            Write-Host ('  [{0}] {1}  有新增' -f (Get-Date).ToString('HH:mm:ss'), $item.Label) -ForegroundColor Green
        }
        $item.Pos = [long]$r.Pos
    }

    $adp = (@(Get-NetAdapter -ErrorAction SilentlyContinue |
              Where-Object { $_.Status -eq 'Up' } |
              Sort-Object Name | ForEach-Object { $_.Name }) -join ',')
    if ($adp -ne $lastAdp) {
        Write-Out '网卡' ('Up 的网卡集合变成：' + $adp)
        $lastAdp = $adp
        Write-Host ('  [网卡] {0}' -f $adp) -ForegroundColor DarkGray
    }

    $hostsPath = Join-Path $env:WINDIR 'System32\drivers\etc\hosts'
    $hc = 0
    if (Test-Path $hostsPath) {
        $hc = @(Get-Content $hostsPath -ErrorAction SilentlyContinue |
                Where-Object { $_ -match '^\s*(127\.0\.0\.1|::1)\s+\S' }).Count
    }
    if ($hc -ne $lastHosts) {
        Write-Out '网卡' ('hosts 指向本机的域名变成 ' + $hc + ' 条')
        $lastHosts = $hc
    }

    Start-Sleep -Seconds $IntervalSec
}

Write-Host ''
Write-Host ('  采集结束，共记录 {0} 批新增内容' -f $total) -ForegroundColor Cyan
Write-Host ('  结果：{0}' -f $OutFile) -ForegroundColor Cyan
Write-Host '  把这个文件交给 DSH，就能照它写各家加速器的 .ini 适配器。' -ForegroundColor Gray
Write-Host ''

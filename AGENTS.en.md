# AGENTS.md — Project Guide for AI Agents

> [中文](AGENTS.md) | English
>
> This file is written for **AI agents that are going to change this project or help the user troubleshoot problems** (DSH / Claude / Codex / Cursor, etc.).
> Human readers should see [README.md](README.md) or [README.en.md](README.en.md); to understand "why it is written this way", see [DEVELOPMENT.md](DEVELOPMENT.md).
>
> Goal: let an agent read this repository, make the right code changes, and verify before handing off — **without causing the user any trouble**.

---

## 1. One-Line Positioning

A Windows PowerShell 5.1 script that, once every 20 seconds, pings two lines at the same time — the "gateway" and a "public probe point" — and writes the results into a CSV; log adapters then stitch "which accelerator was running at that moment, in what state, on which node" onto the same row. The analysis report uses this to decide which hop is stuck.

**What it does not solve**: it does not measure the game-server segment, does not do bandwidth speed tests, and does not replace packet capture.

---

## 2. Hard Constraints (violating one is a bug — do not "optimize" it away)

| Constraint | Rationale |
|---|---|
| **PowerShell 5.1 syntax compatibility** | The target users have "the PowerShell that ships with Windows" and cannot be asked to install 7 |
| **`.ps1` must be UTF-8 with BOM; `.bat` must be GBK 936; `.md` without BOM** | 5.1 parses BOM-less UTF-8 as GBK, so Chinese paths break outright |
| **Before delivery it must pass**: 0 syntax-parse errors + exactly **11** `PSScriptAnalyzer` baseline entries | See §6 |
| **Do not add config files such as `PSScriptAnalyzerSettings.psd1`** | Project convention: solve the problem in the code, do not rely on suppressing warnings |
| **Do not hardcode any absolute path** | Open-source project; other people's machines differ. The log path has been changed to auto-discovery + `_路径缓存.txt` |
| **Do not use `Start-Job` for long tasks** | Background jobs die when the parent process exits; use `Start-Process -PassThru` |
| **Do not `Stop-Process` by command-line pattern** | The filter string is in your own command line, so you kill yourself along with it (shows up as `exit code 4294967295`, no output) |
| **Do not touch the historical numbers in `项目记录.md`** | Those are the real records of that time; to correct one, explain it in a new entry |
| **Restart background monitoring after every change** | Otherwise the old code keeps running (this once left 67 minutes of data completely empty) |

---

## 3. Directory and File Responsibilities

```
网络质量与加速器监控.ps1   Main script (~4,200 lines, single file, no dependencies)
网络质量与加速器监控.bat   Menu entry point (GBK), invokes the .ps1 above
采集加速器日志.ps1/.bat    Helper tool: pulls out a given accelerator's logs, to make writing new adapters easier
加速器适配\*.ini           Log parsing rules for 16 vendors (one file per vendor, plain text)
README.md / README.en.md   Chinese / English documentation
AGENTS.md                  This file (hard constraints / conventions / pitfalls / four-step adapter guide)
DEVELOPMENT.md             Dev documentation: architecture, per-round lifecycle, full verdict-rule table, performance ledger, design tradeoffs, common-change SOP
CHANGELOG.md               Version history (version headings extracted from the dev log)
项目记录.md                Dev log: for each version "what changed / why / how verified / result"
加速器适配指南.md          Steps for adapting and accepting a new adapter
诊断工具\                  Local diagnostic scripts (**not part of the open-source release**, excluded by .gitignore)
```

**Runtime artifacts (not in the repository)**: `网络监控.csv` (21 columns of raw data), `运行日志.txt`, `历史报告\`, `加速器适配\_路径缓存.txt`, `加速器适配\_节点缓存.txt`, `探测目标.txt`.

---

## 4. Entry Point and Parameters

```powershell
-param -Action <character> [-WanIp <IP>]
```

| `-Action` | Purpose | Time |
|---|---|---|
| `Status` | Print the current status (`[3]`) | ~6 s |
| `Report` | Generate the analysis report (`[4]`); recomputes verdicts under the **current rules** | ~3–6 s |
| `Detect` | Probe the accelerator / VPN and how it takes over traffic (`[6]`) | **~15–19 s** (it scans process module tables; the time is spent deliberately in exchange for accuracy) |
| `Start` / `Stop` | Start / stop sampling in the background; `Stop` also archives a report on the way | Fast |
| `Run` | The background monitor itself (launched by `Start`; **do not run it manually for long debugging sessions**) | Resident |
| `Ensure` | Health check: start it if it is not running; if it is running but the data has not updated for >6 minutes, judge it false-alive, stop it first, then start it | Fast |
| `Autostart` | Turn boot autostart on / off (writes `HKCU\...\Run`) | Fast |
| `History` | Browse `历史报告\` | Fast |
| `Toggle` | Switch used by the menu | Fast |

`-WanIp` is used only when the probe target is specified explicitly; otherwise the order is: `-WanIp` → `探测目标.txt` → automatically pick a public IP that responds.

---

## 5. Data Format (do not guess — follow this)

**`网络监控.csv` (21 columns, fixed order, migrate by column name)**

```
时间,网关_平均ms,网关_抖动ms,网关_丢包,网关峰值ms,
公网_平均ms,公网_抖动ms,公网_丢包,公网峰值ms,同步尖峰,
判定,加速状态,加速游戏,加速节点,出口IP,
节点推断,节点IP,节点归属,区服,节点进程,探测路径
```

- `判定` is computed **at write time** with the rules in force then; the report recomputes it under the current rules every time, but the CSV text itself is never changed.
- `探测路径` = `隧道` / `直连`, measured by `Find-NetRoute` (**not** inferred backwards from the acceleration mode).
- When not a single packet comes back, latency / jitter / packet loss are written as `0/0/0` and the verdict is written as `无法探测`.

**Keys of `加速器适配\<厂商>.ini`** (`key=value`; lines starting with `#`/`;` are comments; key names are lowercase)

| Key | Meaning |
|---|---|
| `name` | Display name |
| `process` | Primary process name; **multiple names may be separated with `|`** (e.g. `GuGuai.exe|gglauncher.exe`) |
| `whenproc` | Helper process name: a process that exists only while accelerating (UU / 逍遥 use this) |
| `logname` | Log file name wildcard (e.g. `socket-*.log`); **if omitted, no log is guessed** |
| `logpath` | Manual path override, **normally not needed** (by default auto-discovery + cache) |
| `on` / `off` | State-criterion regexes: the last `on` later than the last `off` = accelerating |
| `begin` | Upper bound for the field scan; backtracking stops when it hits (may be omitted when identical to `on`) |
| `game` / `region` / `node` / `server` / `mode` / `egress` | Value regexes for each field; **the 1st capture group is taken** |

**ini file encoding: UTF-8 with BOM + CRLF.** Reading uses `[System.IO.File]::ReadAllLines()` (without an encoding argument), which decodes as UTF-8 and strips the BOM automatically; **a Chinese ini without a BOM is force-decoded as UTF-8 by .NET, so Chinese comments and names turn straight into mojibake**.

---

## 6. Verification Workflow (run it on every code change)

```powershell
# 1) Syntax parsing
$err=$null
[void][System.Management.Automation.Language.Parser]::ParseFile('网络质量与加速器监控.ps1',[ref]$null,[ref]$err)
$err.Count    # must be 0

# 2) Static analysis (Import-Module first, then -Path; passing a psd1 via -Settings falsely zeroes it out and returns 0 items)
Import-Module "$env:USERPROFILE\.vscode\extensions\ms-vscode.powershell-*\modules\PSScriptAnalyzer\*\PSScriptAnalyzer.psd1" -Force
(Invoke-ScriptAnalyzer -Path '网络质量与加速器监控.ps1').Count   # must be 11
```

**The 11 baseline entries** (not targets to fix, but three known categories):

| Rule | Count | Why it stays |
|---|---|---|
| `PSAvoidUsingWriteHost` | 4 | The colored console menu must use `Write-Host`; switching to `Write-Output` loses the colors |
| `PSReviewUnusedParameter` | 5 | False positives from that rule (the parameters really are used) |
| `PSUseShouldProcessForStateChangingFunctions` | 2 | `Start-Monitor` / `Stop-Monitor` are local scripts and do not need `-WhatIf` |

3) After the change you must **restart background monitoring** (`-Action Stop` then `-Action Start`), and run `-Action Status` once to confirm nothing is broken.

---

## 7. Adding a New Accelerator Adapter (the most common contribution scenario)

**Four steps, and not one of them can be skipped.**

1. **Sampling**: have the user **really accelerate once** with that accelerator, and note the two timestamps "start / stop".
   - Sampling must start a separate process with `Start-Process -WindowStyle Hidden -PassThru`; **`Start-Job` must not be used**.
   - The sampling script must record: new processes, new drivers, network adapters, route count, default route, and file-length changes in the install directory.
2. **Find the log**: prefer `*.log` inside the install directory; note that it may be `.txt`, that it may be exclusively locked (read it with `FileStream + FileShare.ReadWrite`), and that it may mix GBK/UTF-8.
3. **Write the ini**: fill in the keys from §5; **first check the regex hit count line by line against the real log** (each should hit at least once, with sensible captured values).
4. **Two-way verification**:
   - Cut a copy of the log that starts after an `on` and ends before an `off`, put it into the **real log directory** and set its mtime to the newest (`Resolve-AccelLogPath` takes the newest by wildcard), then run `-Action Status` and see whether it reports `加速中·<厂商>`.
   - Then run once more against the real log and see whether it reports `未加速·<厂商>在跑`.
   - **Do not point the ini's `logpath` at the copy** — that route was measured and does not work.

Finally update `项目记录.md` (four-part entry) and the support table in `README`.

---

## 8. High-Frequency Pitfalls (all dug out of real testing)

| Pitfall | Symptom | Correct approach |
|---|---|---|
| `|` forgotten to escape | In a regex `|` means "or"; an empty branch matches tens of thousands of places and the edited text is left mangled | Always assert "matches exactly 1 place" before editing |
| Anchor covers only the start of the line | After replacement, the tail of the next line is thrown onto the previous line | The anchor must cover the **whole line** (including the trailing newline) |
| Variable case | `$N` (newline) overwritten by `$n` (counter), the newline written as a literal `1`, and two lines glued together | Make variable names distinguishable; do not use single letters |
| `$` inside double quotes | When patching, `$PID` / `$PSVersionTable...` are expanded into the code **at the moment the patch is generated** | Generate code with a single-quoted here-string |
| Backticks inside double quotes swallow characters | When concatenating Chinese text, `` `f ``/`` `0 ``/`` `b `` are treated as escapes: `f`→form feed (0x0C), `0`→NUL, `b`→backspace — in the file this shows up as "**for** written as FF+or", "**0x**80070002 becomes NUL+x…", ".**bat** becomes BS+at" | Always use **single-quoted** strings / single-quoted here-strings for Chinese text; after writing to disk, scan for `[char]12,0,8` |
| `if` stuffed into `-f` | `-f (if(...){...})` is a syntax error | Use `$(if(){}else{})` |
| `Write-Host` output cannot be captured | `& script.ps1 ... | Out-String` captures nothing (it is on the information stream) | Redirect with `*>&1` |
| Taking an old version with `git show | -join` | Joining the lines breaks the syntax structure, so the measured performance is fake | `cmd /c "git show ... > file"` |
| Log currently being written | `ReadAllText` throws `being used by another process` | `FileStream` + `FileShare.ReadWrite`; distinguish "read 0 bytes" from "the file is really empty" |
| `Start-Job` for a long task | The job dies as soon as the parent process exits | `Start-Process -PassThru` |
| Scheduled task with a bare `pwsh.exe` | Registration fails with `0x80070002` (PATH is not used) | Write the absolute path; the Store version needs the version-independent alias |
| `New-ScheduledTaskAction -WorkingDirectory ''` | Reports "the parameter cannot be null or empty" | When it is empty, simply do not pass that parameter |
| `RepetitionDuration=[TimeSpan]::MaxValue` | The task XML errors out as out of range | Do not write this parameter and repetition is infinite |
| Non-interactive mode | `Read-Host` in the script throws immediately | Add a switch such as `-Yes` to skip interaction |
| **Date-rotated logs** | The path cache remembers an old file such as `app_2026-11-27.log`, and that file never goes away → every day it reads yesterday's copy, showing "not accelerating" while it clearly is | After a cache hit, **still** take the newest by `LastWriteTime` in the same directory (fixed in v12.6) |

---

## 9. Fixed Order for Troubleshooting User Problems

1. `-Action Status` — check whether monitoring is running, how long ago the last sample was, what the accelerator was identified as, and whether `探测走` is a tunnel or direct.
2. `运行日志.txt` — look at "what time it started / what time it stopped / how it stopped". **If the words "采样循环异常退出" are absent, it was killed from outside or crashed natively** (managed finally never got a chance to run).
3. The last few rows of `网络监控.csv` — look at the verdict distribution, and first separate `无法探测` from "genuinely fine".
4. Only run `-Action Detect` when you need to judge "whether the accelerator can be recognized" (15+ seconds — do not rush it).

**The rule for judging "which hop is stuck"**: gateway and public network **break together in the same round** → last-hop Wi-Fi link (local wireless); **only the public side breaks** → beyond the router / the egress; **cannot be measured inside the tunnel** → mark it `无法探测`, which does not count as normal.

---

## 10. Pre-Commit Self-Check List

- [ ] 0 syntax-parse errors
- [ ] `PSScriptAnalyzer` exactly 11 entries
- [ ] `.ps1` with BOM, CRLF; `.bat` is GBK
- [ ] No newly added absolute paths / personal information (user name, machine name, private directories)
- [ ] Background monitoring restarted and one `Status` run passed
- [ ] `项目记录.md` has a four-part entry added; `CHANGELOG.md` updated accordingly
- [ ] The change is in **the project the user named**, with no incidental edits to other projects in the same directory

---

## 11. Packaging and Releasing

Two hard rules, both paid for with a broken release:

| Rule | Why |
|---|---|
| **The zip file name is always ASCII**: `net-quality-accelerator-monitor-v<version>.zip` | When the name contains Chinese, GitHub drops it during upload and falls back to `default.zip`. The platform cannot rename an uploaded asset — the only fix is deleting it and uploading again |
| **The top-level folder inside is the Chinese project name**: `网络质量与加速器监控` | That folder is what the user double-clicks, so it has to read as a name. It also keeps the unzipped files from spilling across the desktop or the download folder |

Packaging steps (run from the repository root):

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

**`CreateFromDirectory` must receive `$root` (the Chinese-named folder) with `includeBaseDirectory = $true`.** Pass its parent `$stage` instead and the archive gains one extra layer, so unzipping lands on a random name before you reach the project folder.

Three checks after packaging:

1. The top-level folder reads `网络质量与加速器监控`, and there is exactly **one**
2. The entry count equals the number of files `git ls-files` reports
3. Record `Get-FileHash -Algorithm SHA256` and put it in the **release notes** (not in the ledger — otherwise you get edit doc → package changes → hash changes → edit doc again)

When publishing: **confirm the attachment shows the right size before clicking Publish**. A failed asset upload wipes the title and notes of a GitHub draft (the draft survives, the contents do not). A release body can be edited afterwards, so that never needs a new version.
## 12. License

MIT. If you are willing to contribute back after your changes, open a PR; if not, that is fine too — take it and use it however you like.

**Author**: Dongyue — requirements, design tradeoffs, item-by-item acceptance; DSH (DeepSeek Harness) — the author's AI development assistant (agent), taking part in coding, testing, and documentation under the author's guidance.
**Disclaimer**: see the "Disclaimer" section of [README.md](README.md) (read-only, injects nothing; data stays on the local machine only; provided as-is under MIT).

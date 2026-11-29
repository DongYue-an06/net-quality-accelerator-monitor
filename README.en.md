# Net Quality & Accelerator Monitor

**网络质量与加速器监控** · [中文说明](README.md) | English

A single PowerShell script for Windows that **continuously records your network quality over hours, then tells you which hop is failing, which accelerator was running at the time, and which node it used.**

No installation. No registry writes (unless you turn on "start at boot"). No data uploaded.

---

## The problem it solves

Your game lags at night, you open a speed-test site, everything looks fine — because **lag comes in bursts of a few seconds**, and a one-shot speed test will never catch it.

And "lag" has at least three completely different causes, with opposite fixes:

| Where it fails | What you see | What to do |
|---|---|---|
| **The last hop** (PC ↔ access point, the wireless segment) | Latency and loss spike together with the gateway | Move closer, avoid metal obstructions, ask roommates to stop downloading |
| **The campus / building uplink** (past the router) | Only the internet side is bad; the gateway stays clean | Play off-peak, use an accelerator, switch egress (phone hotspot) |
| **The accelerator's own tunnel** | It says "accelerating", but latency is worse than direct | Change node, change mode, change accelerator |

Without continuous recording you cannot tell these apart — and **with an accelerator running it gets harder**, because whether your packets actually entered the tunnel is invisible from the accelerator's own "accelerating" badge.

That is exactly what this script records.

---

## Screenshots

> What each menu item actually looks like (click to open full size).
> The third-party accelerator client visible in some shots is only there to show *what the monitor displays*; it is unrelated to this project.

| Screen | What it shows |
|---|---|
| <img src="images/开始监控.png" width="560"> | **[1] Start monitoring** — spawns a background sampler; closing this window does not stop it. One round every 20 s |
| <img src="images/关闭监控.png" width="560"> | **[2] Stop monitoring** — stops and writes a report into `历史报告\` automatically |
| <img src="images/查看状态_运行中已加速.png" width="560"> | **[3] Status (while accelerating)** — which AP, whether probes go through the tunnel, which accelerator / node was recognised |
| <img src="images/查看状态_运行中未加速.png" width="560"> | **[3] Status (no accelerator)** — just the two ping lines |
| <img src="images/质量报告.png" width="560"> | **[4] Report** — grouped by hour / verdict / accelerator / node, with a verdict glossary at the end |
| <img src="images/加速器探测_已加速路由模式.png" width="560"> | **[6] Detect: route mode** — it created a virtual adapter and inserted thousands of routes |
| <img src="images/加速器探测_已加速进程模式.png" width="560"> | **[6] Detect: process mode** — nothing visible on adapters or routes; only its own log tells |
| <img src="images/加速器探测_已加速进程模式_推断节点.png" width="560"> | **[6] Inferred node** — reverse-guessed from connection table + IP geolocation, and labelled *inferred* |
| <img src="images/加速器探测_未加速.png" width="560"> | **[6] When nothing is accelerating** — says "no takeover seen" instead of guessing |
| <img src="images/历史报告.png" width="560"> | **[7] Past reports** — one archived on every stop, so you can compare periods |
| <img src="images/开机自启功能.png" width="560"> | **[8] Start at boot** — re-launches sampling after login (off by default) |

---
## Quick start

**Download**: <https://github.com/DongYue-an06/net-quality-accelerator-monitor>

- **New to it?** The zip ships `请双击网络质量与加速器监控bat文件使用.txt` — a step-by-step Chinese guide for first-time users, including a FAQ
- **Just want to use it**: download `net-quality-accelerator-monitor-v12.8.1.zip` from the Assets section of [the latest release](https://github.com/DongYue-an06/net-quality-accelerator-monitor/releases/latest), unzip it into its own folder, done. If the download link is broken or something looks wrong, please [open an issue](https://github.com/DongYue-an06/net-quality-accelerator-monitor/issues)
- **Want to modify it / add a 17th accelerator**: `git clone https://github.com/DongYue-an06/net-quality-accelerator-monitor.git`, then read [AGENTS.md](AGENTS.en.md) and [加速器适配指南.md](加速器适配指南.en.md)

**Requirements**: Windows 10 / 11, PowerShell 5.1 (built in — PowerShell 7 not needed).

1. Unzip the whole folder somewhere — **into its own folder**, not scattered onto your Desktop or into an existing folder, so it does not mix with your own files (and not into a directory that needs admin rights, such as `C:\Program Files`)
2. Double-click **`网络质量与加速器监控.bat`**
3. Press `1` to start monitoring — it runs in the background and **keeps running after you close the window**
4. Play a few matches, or leave it on for hours, then press `4` for the report

Menu:

```
 [1] Start monitoring   runs in background, survives closing the window
 [2] Stop monitoring    also archives the current report
 [3] Show status        which AP, tunnel or direct, accelerator recognised yet
 [4] Generate report    per-hour / per-verdict / per-accelerator stats + glossary
 [5] Set probe target   default 223.5.5.5 (AliDNS); can be a game server IP
 [6] Detect accelerator does the script recognise your accelerator / VPN?
 [7] Report history     browse reports auto-saved at each stop
 [8] Start at boot      resume sampling after reboot (off by default)
```

Or from the command line:

```powershell
powershell -File 网络质量与加速器监控.ps1 -Action Status    # current state
powershell -File 网络质量与加速器监控.ps1 -Action Report    # generate report
powershell -File 网络质量与加速器监控.ps1 -Action Detect    # detect accelerator
powershell -File 网络质量与加速器监控.ps1 -Action Start     # start sampling in background
powershell -File 网络质量与加速器监控.ps1 -Action Stop      # stop and archive report
```

---

## How it measures

Every **20 seconds** it fires one packet at each of two targets **in the same millisecond**, twenty times per round:

- **Gateway** — the access point / router you are attached to ("last hop")
- **Public probe** — default `223.5.5.5`, representing "past the building uplink"

Aligning the two in time is what lets it localise the fault:

- both sides interrupted **together** → the wireless last hop
- **only** the public side interrupted → past the router
- both slow but no loss → queueing, not a fault

Each round also records:

- whether the packet went through a tunnel or direct (`Find-NetRoute`, **measured**, not guessed from "route mode")
- which accelerator was running, its state, node and region

---

## Supported accelerators

Built-in log rules for **16 vendors** (`加速器适配\*.ini`, one plain-text file per vendor, editable):

| Vendor | Source | Fields |
|---|---|---|
| 给梨 (GeLi), 迅雷 (Xunlei) | log | state / mode / game / node / region |
| 古怪 (GuGuai) | log | state / mode / game / region / node / egress IP |
| 雷神 (LeiShen) | log | state / mode / game / node / **egress IP** |
| 奇游 (QiYou) | log | state / mode / node / region |
| 鲜牛 (XianNiu) | log | state / mode / game / region / node |
| 小黑盒 (XiaoHeiHe) | log | state / game |
| 迅游 (XunYou) | log (binary breadcrumbs) | state |
| 游帮帮 (YouBangBang) | log | state / game |
| AK, TM加速器, TT语音 | log | state / mode / game / region / node / server |
| biubiu | log | state / game |
| CC加速器 | config file | state / node / region |
| UU | **helper process** (encrypted logs) | state |
| 逍遥 (XiaoYao) | **helper process** (writes no log) | state |

**You do not need an adapter.** Detection has three layers, and missing any layer never breaks the core function:

1. **Generic signals (zero config)**: only what Windows exposes — adapter type, point-to-point prefix, route bloat, default route, WFP drivers, system proxy. Any accelerator/VPN that hijacks traffic via "virtual adapter + route injection" or "virtual adapter + per-process filter" is caught, **with no vendor knowledge**.
2. **Log adapters (optional)**: fills in game / node / egress IP — things only the accelerator itself knows. Missing ini, missing log or unmatched rule just means fewer columns.
3. **Fallback**: with insufficient evidence it writes "unknown", **never "not accelerating"** — recording "accelerating but unrecognised" as "not accelerating" would corrupt every comparison.

**Known to be detectable only as "client running"**: 外星仔 (ETAlien) — no log, no adapter, no route change, no public SDK; genuinely traceless at OS level.

**VPNs are recognised too**: ZeroTier, Tailscale, WireGuard, Clash, OpenVPN are identified by name / engine modules / tunnel adapter; the status page says "suspected VPN tunnel" instead of "accelerating", because their latency does not represent your game hop.

---

## Files it writes

| File | Contents | Keep? |
|---|---|---|
| `网络监控.csv` | one row per round (21 columns); old files are **migrated by column name**, no history lost | yes — it is the raw data |
| `运行日志.txt` | only start / stop / how it stopped | use it when the monitor "disappeared" |
| `历史报告\` | report text auto-saved at each stop | keep for comparisons |
| `加速器适配\*.ini` | per-vendor log rules, add or edit freely | goes with the repo |
| `_路径缓存.txt` | auto-discovered log paths | local cache, not committed |

---

## Verdict glossary

Exact meaning of every verdict word (thresholds are also documented in the script header):

| Verdict | Meaning |
|---|---|
| Normal | 0% loss, jitter ≤25 ms, average ≤80 ms |
| Minor jitter | jitter 25–60 ms with loss ≤5% |
| Air spike | jitter >60 ms, gateway and public peaks at the same instant (last hop stalled, no loss) |
| Air loss | both sides lost packets in the same round |
| Air congestion | public latency >80 ms and loss ≥10%, gateway also degraded |
| Air high latency | public latency >80 ms, gateway degraded with it |
| Egress jitter | jitter >60 ms, gateway unaffected |
| Egress high latency | average >80 ms, no loss |
| Egress loss | public loss ≥10%, average ≤80 ms |
| Egress congestion | public average >80 ms and loss ≥10%, gateway clean |
| Undetectable | none of the 20 packets came back (ICMP filtered, or packets died inside the tunnel) |

> 60 / 80 / 10 are empirical lines, not physics. 80 ms is where people start to feel it;
> the gateway threshold is 60 ms because many access points rate-limit their own ICMP replies —
> they raise jitter only, not latency or loss, so both must exceed the line to call it "this hop is really congested".

---

## Known limitations

- **Only the "local machine → public probe" segment is visible.** The game-server segment is not, unless you set the probe target to that server IP (many game servers ignore ICMP and will show "undetectable" forever).
- **Egress IP is usually unavailable.** It is the address the far side sees after the accelerator's NAT — this machine (even as SYSTEM) does not have it. A few vendors write it into their logs.
- **ICMP may not return in route mode.** When the accelerator pushes the probe packets into the tunnel too, and the tunnel does not forward ICMP, you get "undetectable". That is **not a broken network**; the report marks "went through tunnel but got nothing back" separately and never counts it as "normal".
- **Node location is inferred.** It uses a free IP database, labelled as inferred — it may be the datacenter location rather than the real node city.
- **Not every accelerator writes a readable log.** UU encrypts, 逍遥 writes nothing, 外星仔 is traceless — those three can only be detected as "running".
- **First run on a new machine**: if the accelerator client is not running, the script cannot find its install path — launch that accelerator once so it can be discovered (then it is cached in `_路径缓存.txt`).

---

## FAQ

**Q: It says "undetectable" — is my network broken?**
Not necessarily. Check "probe path" in `[3]`: if it says "accelerator tunnel", the tunnel probably does not forward ICMP; if it says "direct", that probe target ignores you — try another one via `[5]`.

**Q: What does "running · WFP type" mean?**
The client is running and WFP filter drivers are present, but **whether it is actually accelerating at this moment cannot be determined**. Such accelerators filter per-process traffic: no adapter, no route change, no local trace. The script writes "unknown" rather than guessing.

**Q: What if I run several accelerators at once?**
Each is listed (`N accelerators present`), with per-vendor detail on the status page and in `[6]`. Note that **two accelerators sharing the same virtual adapter cannot accelerate simultaneously** — the last one wins.

**Q: Does it slow my machine down?**
The background process holds roughly 100 MB private memory; `[3]` shows live numbers. `-Action Detect` walks every process module table and takes ~15 s on purpose — **trading time for detection rate**.

**Q: Is any data uploaded?**
No. Apart from node geolocation, which queries the public `ip-api.com` (IP only, nothing else), everything stays local.

---

## Repository layout

```
网络质量与加速器监控.ps1        main script (~4,200 lines)
网络质量与加速器监控.bat        menu entry (double-click this)
采集加速器日志.ps1              helper: capture a vendor's log to author a new adapter
采集加速器日志.bat              same, double-clickable
加速器适配\                     log rules for 16 accelerators (.ini)
README.md / README.en.md        Chinese / English docs
AGENTS.md / AGENTS.en.md        guide for AI agents (hard rules, conventions, pitfalls)
DEVELOPMENT.md / .en.md         developer docs (architecture, verdict rules, performance, trade-offs)
CHANGELOG.md / CHANGELOG.en.md  version history
LICENSE                         MIT
项目记录.md / 项目记录.en.md    development ledger — full English translation (the Chinese file is authoritative)
加速器适配指南.md / .en.md      acceptance procedure for new adapters
```

---

## Disclaimer

- **Read-only. No injection.** This tool does not inject into processes, hijack traffic, modify game files, edit `hosts`, change DNS, or install drivers. It reads only public local information: the process list, adapters and routes, the `hosts` file, and the log files that **each accelerator writes itself**.
- **The only system change** is the optional "start with Windows" toggle (menu `[8]`, off by default). Enabling it writes one command into `HKCU\Software\Microsoft\Windows\CurrentVersion\Run`; click it again to remove it.
- **Your data stays local.** `网络监控.csv`, `运行日志.txt` and `历史报告\` are written next to the script and never uploaded. The single outbound request is the relay-location lookup: a **peer IP** is sent to `ip-api.com` to get a city name (cached in `加速器适配\_节点缓存.txt` for 30 days).
- **Not affiliated with any accelerator vendor.** This project is not authorised by, endorsed by, or connected to any vendor. Log formats can change at any time; when a log can't be parsed the script shows "cannot read" / "cannot probe" instead of guessing a plausible-looking number.
- **Provided "as is" under MIT.** Any direct or indirect consequence of using this tool is the user's own responsibility, and the author provides no warranty of any kind.
- **Respect third-party terms.** Follow the user agreement of any accelerator or game you use. This tool provides no way to evade detection and does not encourage doing so.

MIT — use it, change it, sell it, just keep the copyright notice. See [LICENSE](LICENSE).

If it helps, a star is appreciated. If you hit an accelerator that is not recognised, paste the `[6]` output in an issue and an adapter can be added.

## Author

- **冬月 (Dongyue)** — author: requirements, design trade-offs and item-by-item acceptance are all his work.
- **DSH (DeepSeek Harness)** — the author's AI development assistant (an agent) that takes part in coding, testing and documentation under his direction.

> The script UI only prints "作者：冬月 & DSH"; this explanation is intentionally not shown on screen.

- PowerShell / .NET
- [PSScriptAnalyzer](https://github.com/PowerShell/PSScriptAnalyzer) — static analysis before every commit
- [ip-api.com](https://ip-api.com/) — free node geolocation

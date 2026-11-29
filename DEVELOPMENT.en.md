# Development Guide — Net Quality & Accelerator Monitor

> [中文](DEVELOPMENT.md) | English
>
> This document explains **why the code is written this way** and **what to touch when you change it**.
> Just want to run it: see [README.md](README.md). Want an AI agent to change the code: see [AGENTS.md](AGENTS.md) (that one is a list of hard rules; this one is the design rationale).
> Version history: [CHANGELOG.md](CHANGELOG.md). The story behind every change: [项目记录.md](项目记录.md).

---

## 0. Who should read this

- People who want to **add an accelerator adapter**, add a field, or change the verdict rules for this project;
- People who want to understand "why does Detect take 15 seconds", "why not WPF here", "why does it report normal while packets are being lost";
- People taking over user troubleshooting (read it alongside the triage order in AGENTS.md §9).

---

## 1. Design goals and boundaries

**Goal**: answer one question while **depending on no third-party software, injecting into no process, and capturing no packets**—

> When it stutters right now, is it stuttering on the "my PC ↔ dorm AP" hop, or past the router / at the egress?

**What it does not do** (all deliberately excluded):

| Not done | Why |
|---|---|
| Does not measure the game-server segment | The game server's ICMP is unavailable; only some point on the public backbone can be measured — forcing it would turn into guessing |
| No process injection / no hooking | Anti-cheat is running; the risk of injection being flagged as a cheat far outweighs the benefit |
| No packet capture | Needs a driver, needs elevation, low success rate on other people's machines, and users cannot read the analysis anyway |
| Does not read the accelerator UI | See §8 item 3 |
| No bandwidth speed test | It would saturate the link and pollute exactly what it is trying to measure |

**The only hard requirement**: PowerShell 5.1 (built into Windows), install nothing.

---

## 2. Lifecycle of one round (20 seconds)

The main loop is in `Invoke-Loop` (`网络质量与加速器监控.ps1:3959`). One round roughly goes:

```
① Measure-Pair (:347)          gateway + public, 20 packets each, fired together, about 20 seconds
        ↓
② Get-Verdict (:434)           use the numbers from both sides to judge "which hop is stalling"
        ↓
③ Initialize-RoundSnapshot (:633)   take this round's "process table / driver table / connection table" snapshot
        ↓
④ Get-AccelState (:2040)       accelerator state (adapter signals + log adapter + process recognition)
        ↓
⑤ assemble 21 columns, write CSV   one row per round; migrate old data by column name
```

**Why the snapshot is at ③ and not before ①**: the snapshot has a 15-second TTL (`$script:SnapTtlSec`). If taken **before** the 20-second ping, the TTL is mostly expired by the time the ping finishes — a wasted fetch. Taken after the ping, the 5–10 queries that follow in the same round all hit the same snapshot.

---

## 3. Code map

Single file, about 4,280 lines, partitioned by comments (line numbers are for v12.6):

| Range | Responsibility |
|---|---|
| `1–110` | Header comment: purpose, usage, output, verdict vocabulary |
| `112–160` | Constants and run log (`$AppName` / `$AppVersion` / `Write-RunLog`) |
| `162–268` | Output helpers: `Write-C` color, `Get-DisplayWidth` CJK width, `Write-Table` aligned tables |
| `269–433` | Network measurement: `Resolve-Gateway`, `Get-ActiveLinkInfo`, `Get-RttStat`, `Measure-Pair` |
| `434–494` | **Verdict rules** `Get-Verdict` (§6) |
| `495–679` | Accelerator recognition overview comment + `Resolve-Target` + snapshot layer |
| `680–821` | `Get-VpnSignal`: adapter / route / hosts / system proxy signals |
| `822–1137` | `Get-AccelProcess`: process recognition (4 kinds of evidence, §5.4) |
| `1138–1542` | Log adaptation: read ini, encoding detection, candidate discovery, **path resolution and sessions** (§5.3) |
| `1543–1780` | `Read-AccelLogState`: scrape "accelerating or not + game / node / region" out of the log |
| `1712–1808` | `Get-WfpAccelSignal`: WFP / filter driver state |
| `1809–2039` | Node inference: `Get-RelayPeer`, geo lookup (`Resolve-IpPlace`), `Get-AccelAbroadPeer` |
| `2040–2366` | **`Get-AccelState` (final assembly)**: combine all the signals above into one "accelerating·X·mode" line |
| `2367–2524` | `Get-AccelRoster` / `Write-AccelRoster` / `Get-TunnelTraffic`: several vendors present at once |
| `2525–2896` | `Show-AccelProbe`: all output of `[6] Detect accelerator` |
| `2897–3166` | Autostart, inspection (`Invoke-Ensure`), start/stop monitoring |
| `3167–3393` | `Show-Status`: `[3] Status` |
| `3394–3958` | `Show-Report`: `[4] Generate report` (every table lives here) |
| `3959–4054` | `Invoke-Loop`: the sampling main loop |
| `4055–4249` | Report archiving and history browsing |
| `4250–4284` | `switch ($Action)` dispatch |

**Function index (by responsibility)**

| Responsibility | Functions (line numbers) |
|---|---|
| Snapshot | `Initialize-RoundSnapshot` 633, `Test-SnapshotExpired` 654, `Get-SnapProcessList` 659, `Get-SnapDriverList` 660, `Get-SnapTcp` 661, `Get-SnapParentMap` 662, `Get-SnapPathMap` 663, `Get-ProcPath` 665 |
| Accelerator recognition | `Get-VpnSignal` 680, `Get-AccelProcess` 822, `Get-WfpAccelSignal` 1712, `Get-AccelState` 2040 |
| Log adaptation | `Get-AccelAdapterList` 1138, `Convert-LogChunk` 1160, `Get-LogTailText` 1169, `Test-LogLooksEncrypted` 1192, `Get-AccelDiscoverRoot` 1205, `Get-AccelLogCandidate` 1250, `Get-AccelDiscoveredLog` 1294, `Get-AccelLogPathCache` 1386, `Save-AccelLogPathCache` 1407, `Find-AccelLogAuto` 1429, `Resolve-AccelLogPath` 1473, `Read-AccelLogState` 1543 |
| Route inference | `Test-PrivateIp` 1809, `Get-RelayPeer` 1823, `Get-GeoCacheMap` 1861, `Format-GeoPlace` 1882, `Invoke-IpApiLookup` 1898, `Resolve-IpPlace` 1927, `Get-RelayNode` 1973, `Get-AccelAbroadPeer` 2001 |
| Display | `Show-AccelProbe` 2525, `Show-Status` 3167, `Show-Report` 3394 |

---

## 4. Data structures

### 4.1 Snapshot layer (v12.1)

Within one round, the "process table / driver table / connection table / parent-process map / process paths" are each fetched **only once**; every other function goes through `Get-Snap*`. TTL 15 seconds; refetched automatically on expiry.

```powershell
$script:SnapProcs    # Get-Process output (includes MainWindowTitle / SessionId)
$script:SnapDrivers  # Win32_SystemDriver (State / StartMode / PathName)
$script:SnapTcp      # the whole Get-NetTCPConnection table
$script:SnapParents  # pid → parent pid (one Win32_Process pass)
$script:SnapPaths    # pid → absolute exe path (same pass, ExecutablePath)
$script:ModScanCache # pid → module-name list (scanned once per round)
```

When changing code, **do not call `Get-Process` / `Get-NetTCPConnection` directly** unless you are sure it is not on the per-round path (an interactive action in the menu, for example). AGENTS.md §2 records where this hard constraint came from.

### 4.2 Return object of `Get-AccelState` (`:2340`)

| Field | Description |
|---|---|
| `Connected` | Whether it is "accelerating" (the verdict came out true) |
| `Label` | A human-readable line: `加速中·雷神·路由模式·模式四` / `未加速·奇怪在跑` (accelerating · LeiShen · route mode · mode 4 / not accelerating · a client is running) |
| `WhenProc` | Whether it was recognised by the "helper process" criterion (UU / Xiaoyao and the like) |
| `Vendor` / `Mode` | Vendor identifier / the mode number the vendor itself claims |
| `Game` / `Region` / `Node` / `Server` / `EgressIp` | Fields scraped from the log; empty string when unreadable |
| `ProbeVia` | Where the probe packets actually go: `加速隧道（…）` (accelerator tunnel …) / `直连（…）` (direct …), measured by `Find-NetRoute` |
| `RouteCnt` | Total route count (route mode balloons to thousands) |
| `LogPath` / `LogPath2` | Resolved log paths (the second log supplies extra fields) |
| `Signals` | The raw signal objects for adapter / routes / hosts / proxy |
| `Relay*` | Inferred node: connection-table relay, geo text, `ip=process` mapping |
| `Note` | Explanation shown to the user ("the log is encrypted", "the last entry is not accelerating", …); **a non-empty value is usually the reason** |

### 4.3 roster object (`Get-AccelRoster`, `:2367`)

Answers "**what state each simultaneously running vendor is in**", a different job from `Get-AccelState` (**which only answers for the one vendor that won the main verdict**). Fields: `Vendor / Type / State / Why` + `Game / Region / Node / Server / Egress / Mode`.

`State` has four values: `加速中` (accelerating), `已运行·未加速` (running, not accelerating), `已运行·状态未知` (running, state unknown), `已运行·未适配日志` (running, no log adapter).

### 4.4 CSV (21 columns, fixed order)

```
时间, 网关_平均ms, 网关_抖动ms, 网关_丢包, 网关峰值ms,
公网_平均ms, 公网_抖动ms, 公网_丢包, 公网峰值ms, 同步尖峰,
判定, 加速状态, 加速游戏, 加速节点, 出口IP,
节点推断, 节点IP, 节点归属, 区服, 节点进程, 探测路径
```

- When not a single packet comes back, the writing side stores `0/0/0` and writes the verdict as `无法探测` (undetectable) — not 100% loss.
- `判定` is computed **at write time** and never rewritten; `Show-Report` recomputes live with the current rules every time.
- Old CSVs are migrated **by column name** (`Initialize-LogCsv`, `:2897`), so adding a column cannot misalign anything.

### 4.5 Adapter ini (`加速器适配\<厂商>.ini`)

`key=value`; a leading `#` / `;` is a comment; key names are all lowercase. For semantics see AGENTS.md §5; here only three design intents are worth stressing:

1. **`process` can list several (separated by `|`)** — one vendor has a main program plus a tray plus a service, three processes.
2. **If `logname` is not written, it never guesses a log.** This one is hard-won: early on it recursively searched for `*.log` in "the level above the exe directory", and that level is a shared directory for a dozen vendors — TM's log ended up read as Xiaoyao's, and the script's own process got CC's log attached.
3. **`logpath` is a manual override**, normally left empty; rely on auto-discovery + cache (§5.3).

---

## 5. Recognition logic

### 5.1 Adapter / route layer (`Get-VpnSignal`, `:680`)

Zero configuration, vendor-agnostic. Criteria (a hit is appended to `$why`; strong enough sets `Level='strong'`):

| Signal | Why it is reliable |
|---|---|
| Interface type `131` (tunnel) / `23` (PPP) / `53` (vendor virtual) | This is Windows' own classification, more reliable than the name — the name may be "Local Area Connection 3" |
| Point-to-point `/30` `/32` address | The typical look of a tunnel adapter |
| Name / description contains `VPN|TUN|TAP|WireGuard|Clash|ZeroTier…` | Corroborating |
| One adapter carrying hundreds of host routes | Per-destination split tunneling |
| Default route rewritten to point at that adapter | Full takeover |

**A name on its own does not earn strong** (introduced in v11.3): an unauthorised ZeroTier only has a `169.254` link-local address and carries no traffic at all, yet it was reported as "accelerating · route mode". It now requires "the name + at least one hard feature (a real IPv4 / route count / interface type)".

**VPN vs game accelerator are separated**: when VPN-specific words hit, the conclusion reads `疑似 VPN 隧道` (suspected VPN tunnel), not "accelerating · route mode" — different semantics, and VPN latency does not represent the game hop.

### 5.2 WFP / filter driver layer (`Get-WfpAccelSignal`, `:1712`)

Only used as **corroboration** for "process mode", and the vendor must be identified first:

- `$sameVendor` = the running driver belongs to **this vendor** (by whether the driver's PathName falls in that vendor's directory / the company name in its version info).
- Same vendor + has an overseas connection → `加速中·WFP型` (accelerating · WFP type)
- Same vendor but no internet connection → `已运行·WFP型` (running · WFP type)
- **Another vendor's driver → can only say `已运行·WFP型` + note "belongs to another vendor"**. This machine has 6 vendors' drivers running year-round; the early rule "a driver is running + a client is running = accelerating" was right by luck (fixed in v11.0).

### 5.3 Log adapter layer

Resolution order (`Resolve-AccelLogPath`, `:1473`):

```
1. logpath is explicitly written in the ini → use it (manual override)
2. present in _路径缓存.txt → but still take the newest one again in the same directory by logname (see below)
3. auto-discovery (Find-AccelLogAuto): recurse 6 levels down from the process exe directory looking for logname, take the newest
4. none of these → return '', state degrades to "state unknown", never guess
```

**Step 2's "take the newest again" is mandatory**: Xunlei / GeLi / LeiShen rotate their logs by date (`app_2026-11-29.log`). If the cache returned the hit directly, the old file still exists forever → every day it reads yesterday's copy → whose last entry is "stop" → no matter how you accelerate it shows "not accelerating" (this is exactly what v12.6 fixed).

**Encoding**: logs may be UTF-8, GBK, or even **mixed within one file** (CC's `CCGame.log`: HTTP responses are UTF-8, locally assembled strings are GBK). `Convert-LogChunk` (`:1160`) decodes strictly as UTF-8 first, falling back to GBK on failure; `Read-AccelLogState` has an additional Latin-1 fallback (so that a GBK fallback cannot merge `\xA9`+`a` into a Chinese character and swallow the ASCII keyword in between).

**State criterion**: take the **line number** of the last `on` and the last `off`; `onIdx > offIdx` means accelerating. Binary logs (XunYou's Sentry breadcrumbs) have no newlines in the whole file, so it also compares by **character position**.

### 5.4 Process layer (`Get-AccelProcess`, `:822`)

Four kinds of evidence, **one strong piece is enough, weak evidence needs two**:

| # | Evidence | Strength | Notes |
|---|---|---|---|
| ① | Name / path hits the whitelist or path words (`jsq|jiasu|accel|booster|vpn…`) | Strong | Original rule |
| ② | Main window title hits | Weak | **Corroboration only**, and common programs such as browsers are excluded (DSH itself was once misreported by "Apex 加速与…") |
| ③ | A shared engine module of an accelerator / VPN is loaded (`OpenNetfilter.dll`, `nfapi.dll`, `libsocks.dll`, `wintun.dll`…) | **Strong** | Brand-agnostic, the most resistant to new vendors |
| ④ | Local loopback proxy relay: itself listening + another process connects in + ≥3 overseas connections | Weak→strong | Weak evidence only requires the first half; the full set promotes it to strong |
| ⑤ | Parent process chain: up to 3 levels up, an ancestor hits a cheap accelerator test | Weak | Catches the "main program launches a child engine" shape (Xiaoyao's `xiaoyao_booster.exe`) |

**Gate**: module scanning (③) is only done for processes that "have a window / already matched by name / have an overseas connection / are listening on loopback". Walking the full module table measured 2.7 seconds (245 processes, 13,292 modules); the gate is the compromise between performance and recognition rate — the user explicitly chose "recognition rate first, do not narrow the gate".

### 5.5 Assembly order (`Get-AccelState`, `:2319`)

```
transport = reverse-proxy type > route mode ($sig.Level='strong') > process mode ($whenProcSeen) > process mode ($wfp.Running)
label     = accelerating · vendor · transport · vendor mode number
```

**Why `$whenProcSeen` comes before `$wfp.Running`**: the helper-process criterion was enabled precisely because "it creates no tunnel and its log is unreadable"; `$wfp.Running` merely means "some WFP driver is running on the machine", which carries little weight.

---

## 6. Verdict rules (`Get-Verdict`, `:434`)

Inputs: public `$Wan` (average / jitter / loss), gateway `$Gw`, `$HasGateway`, `$Correlated` (both sides' peaks are adjacent).

| Order | Condition | Verdict |
|---|---|---|
| 1 | `$Wan` empty / average empty / loss ≥100 | `无法探测` (undetectable) |
| 2 | average, jitter and loss are **all three 0** | `无法探测` (undetectable — not normal! see below) |
| 3 | average >80 and loss ≥10 | gateway also bad → `空口拥塞` (last-hop congestion); otherwise `出口拥塞` (egress congestion) |
| 4 | average >80 | gateway also bad → `空口延迟高` (last-hop high latency); otherwise `出口延迟高` (egress high latency) |
| 5 | jitter >60 | both sides losing → `空口丢包` (last-hop packet loss); both sides' peaks adjacent → `空口尖峰` (last-hop spike); loss ≥10 → `出口拥塞` (egress congestion); otherwise `出口抖动` (egress jitter) |
| 6 | loss ≥10 | gateway also bad → `空口丢包` (last-hop packet loss); otherwise `出口丢包` (egress loss) |
| 7 | jitter ≤25 and loss ≤5 | `正常` (normal) |
| 8 | everything else | `轻微抖动` (minor jitter) |

Two key design points:

- **"All three are 0" is judged undetectable** (rule 2, v10.6): the writing side stores `0/0/0` when not a single packet came back. Recomputing that as "0 ms with no loss = normal" would beautify "don't know" into "very good" — the normal rate would be inflated and the average latency dragged down by the zeros.
- **"Last-hop packet loss" must come before "loss ≥10 = egress loss"** (the comment on rule 5): reverse the order and simultaneous packet loss on both sides gets misjudged as an egress problem.

**The gateway-bad threshold is `≥60 ms or loss ≥10%`**: an AP occasionally rate-limits its own ICMP, but that **raises jitter only, not latency and loss together**; only when both hit is it really congested on the last hop.

**When changing verdicts**: the recompute block in `Get-Verdict` and the one in `Show-Report` are **two entry points to the same logic** (the latter recomputes so history stays comparable), so change one and you must change both; the verdict vocabulary (`$order`), the statistics (`$cAir` / `$cExit`), the "verdict word notes" appendix of the report, and the documentation at the top of the script must be updated in step.

---

## 7. Performance ledger

Measured on this machine (249 processes / 45 routes, after the v12.1 rework):

| Operation | Time | Times per round |
|---|---|---|
| Full `Get-Process` | ~30 ms | 1 (snapshot) |
| Reading each process's `.Path` (one by one) | **~1,650 ms** | 0 (switched to `ExecutablePath` from the snapshot) |
| The whole `Get-NetTCPConnection` table | ~390 ms | 1 (snapshot) |
| `Win32_SystemDriver` | ~150 ms | 1 (snapshot) |
| `Win32_Process` (parents + paths) | ~31–122 ms | 1 (snapshot) |
| Full module-table scan | **2,748 ms** (13,292 modules) | 0–1 (gate + per-round cache) |

- `-Action Status` ≈ 6 seconds, `-Action Report` ≈ 3–6 seconds, `-Action Detect` **15–19 seconds**.
- **Detect is slow on purpose**: it enumerates the module table of every process the gate lets through, trading time for accuracy. To make it fast you would narrow the gate, at the cost of not recognising new vendors — the user has already ruled on this: **do not narrow it**.

---

## 8. Key design trade-offs (each one settled after hitting a pitfall)

1. **ICMP-first, no TCP probing.** The user explicitly required "rather show that it cannot be measured than switch to a method that also works through the tunnel". TCP is pushed into the tunnel the same way in route mode, so the "nice-looking numbers" it produces are fake.
2. **No process injection / no hooking**: anti-cheat is running; the risk of being judged a cheat far outweighs the benefit.
3. **Does not read the accelerator UI**: Chromium/Electron only open the accessibility tree "when asked", self-drawn UIs cannot be read, UIPI blocks administrator windows, and minimised windows often have no layout tree — **working on this machine does not mean it works on someone else's**. Substitutes: the window title (`MainWindowTitle`, zero risk) + inferred node.
4. **If the egress IP cannot be obtained, write "—" and do not guess.** The egress IP is the address the far side sees behind the data centre's NAT; this machine (even as SYSTEM) does not have that value; it is only readable when the tunnel has also taken over "the address used for the IP lookup".
5. **Drivers stay in the state layer, not stuffed into the process layer**: all 14 running drivers live in `C:\Windows\system32\drivers\`, and the service table has no back-links; only 3 can be found by name, `tap0901` exists in 10 directories (common to OpenVPN), and 8 of the 11 drivers' version info names the same SDK vendor → forcing it would only produce attributions that "look certain but are wrong".
6. **The CSV `判定` column is not recomputed**: keep the fact of "how it was judged at the time"; the report recomputes live with the new rules every time. Both numbers are right, but they mean different things.
7. **Adapters are ini, not code**: adding a vendor does not require touching a 4,000-line script, and one bad regex cannot crash the main flow.
8. **Log paths are auto-discovered + cached, and the cache must still take the newest again** (§5.3).
9. **Single file, no dependencies**: the user wants "double-click and it runs"; splitting into modules brings search-path problems.
10. **Keep the 11 PSScriptAnalyzer baseline entries** and add no config file to suppress warnings: solve problems in the code (`PAvoidUsingWriteHost` is required for the color menu, `PReviewUnusedParameter` is a false positive, `PUseShouldProcess*` is meaningless for a local script).
11. **Slow is fine, as long as it is stated**: before Detect it says "15 seconds, don't rush it"; after a menu choice it prints "the script takes time to load, please wait patiently~".
12. **A local loopback proxy must satisfy all three** to be promoted to strong evidence: Xunlei and Steam also listen on loopback; looking only at "is listening + someone connected" would produce false positives.

---

## 9. How to make common changes

### Add an accelerator
See AGENTS.md §7 (sampling → find the log → write the ini → two-way verification). **Do not write `logpath`** unless auto-discovery really cannot find it.

### Add a CSV column
1. Append the column name to the end of `$CsvHeader` (and bump the `{20}` and the like in the row format string one place further);
2. The migration logic in `Initialize-LogCsv` works **by column name**; nothing to change;
3. Add one argument where `Invoke-Loop` assembles the row;
4. Add display support in `Show-Report` / `Show-Status` if needed;
5. Old data will have this column empty — **that is allowed**; do not backfill.

### Add a verdict word
Sync 5 places: the `Get-Verdict` branch, the `$order` vocabulary, the `$cAir` / `$cExit` statistics, the report appendix "verdict word notes", and the verdict vocabulary at the top of the script.

### Add an `-Action`
1. Add the name to `param`'s `ValidateSet`;
2. Add a branch to `switch ($Action)` (`:4250`);
3. Add a line to the menu `.bat` (GBK encoding!);
4. Add a row to the AGENTS.md §4 table.

### Add an ini key
1. `Get-AccelAdapterList` needs no change (it reads the whole ini into a hashtable);
2. Add the extraction logic in `Read-AccelLogState` (scan backwards from the `on` line, stopping at `begin`);
3. Carry it out in `Get-AccelState` / `Get-AccelRoster`;
4. Update the key table in `AGENTS.md` §5.

---

## 10. Known limitations

1. **Traceless accelerators cannot be judged "accelerating right now"**: ones that write no log, create no adapter, change no route, spawn no temporary process, and use no public SDK (the 外星仔 kind) are traceless at the local level; only "the client is running" can be judged.
2. **A new vendor with a fully in-house SDK and no parent/child link** may not even be recognised as "the client is running" (none of the four gates match).
3. **First use on another computer**: when the client is not running, the script cannot get the exe path and has no cache → you need to start that accelerator once so it can recognise the client itself.
4. **In route mode the probe packets may be pushed into the tunnel**: then `探测路径` shows `隧道` (tunnel), and if the tunnel does not pass ICMP you get "undetectable" — that is a fact, not a fault.
5. **Geo location is inferred**: it comes from the free IP database at `ip-api.com` (mapping "who holds this block" to a city); CDNs and cloud data centres are often labelled with the data centre's location and may be off; cached for 30 days.

---

## 11. Versions, commits and file conventions

- **Version number** changes in exactly one place: `$AppVersion` (printed in the startup line of the run log); also sync the header comment of the script, the top of `CHANGELOG.md`, and the git tag.
- **Write a four-part entry** into `项目记录.md` for every change: what changed / why / how it was verified / the result (line count, byte count). Newest at the top.
- **Pre-commit self-check** is in AGENTS.md §10.
- **File encodings**: `.ps1` UTF-8 **with BOM** + CRLF; `.bat` **GBK (936)** + CRLF; `.md` **no BOM** + CRLF.
- **Commits**: `main` branch, one commit per version; it only counts as closed once the tag is made; use annotated tags (`git tag -a`).

---

MIT License · Authors: 冬月 (Dongyue) & DSH

> **冬月 (Dongyue)** — author: requirements, design trade-offs, item-by-item acceptance.
> **DSH** (DeepSeek Harness) — the author's AI development assistant (an agent), participating in coding, testing and document preparation under the author's guidance.
> For the disclaimer, see the "Disclaimer" section of [README.md](README.md).

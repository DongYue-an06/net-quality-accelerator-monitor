# Version History

> [中文](CHANGELOG.md) | English
>
> This file is compiled from the version entries in `项目记录.md`. **Newest at the top.**
> Each entry records only "what changed"; why it changed, how it was verified, and what pitfalls were hit all live in `项目记录.md`.

- **Docs** (2026-11-29) Repository front door: issue forms (bug with 10 fields, feature with 6, config pointing at the docs) + PR template (the nine self-checks plus four for a new adapter) + GitHub Actions checks (syntax must be clean, encoding and line endings, analyzer stats that do not fail the build); `.gitignore` now includes `.github/`
- **Docs** (2026-11-29) The package gained `请双击网络质量与加速器监控bat文件使用.txt` (an eight-section first-run guide); rebuilt to 5.28 MB / 47 files and the release attachment was replaced (the script itself is still v12.8)
- **Docs** (2026-11-29) `项目记录.en.md` went from an English abstract to a **full translation** (1,246 lines, all 91 entries); the distribution package was rebuilt as `net-quality-accelerator-monitor-v12.8.1.zip` (the script itself is still v12.8, tag `v12.8.1-2026-11-29`)
- **Docs** (2026-11-29) Added `DEVELOPMENT.md` (developer docs: architecture / per-round lifecycle / full verdict-rule table / performance ledger / design tradeoffs / SOP for common changes); rewrote `加速器测试流程.md` as `加速器适配指南.md` (contributor-facing adapter and acceptance guide, git mv preserves history); the script itself is still v12.6
- **v12.7** (2026-11-29) The .bat banner version number now reads automatically from the main script (it used to be hard-coded as v12.4, so version bumps were always missed); fixed the bug where an inserted line was LF and cmd shredded the for statement
- **v12.6** (2026-11-29) Fixed "Xunlei / Geili clearly accelerating yet shown as not accelerating": the path cache no longer pins a log file from an old date
- **v12.5** (2026-11-29) Dropped the signature line on the status/report pages, added a "loading takes time" hint to the menu, changed "tell DSH" to "tell any AI agent", made the README bilingual, added AGENTS.md
- **v12.4** (2026-11-29) Renamed to "网络质量与加速器监控" (Net Quality & Accelerator Monitor) + author/version banner
- **v12.3** (2026-11-29) First round of open-source prep: README / CHANGELOG / .gitattributes; tidied UI text and comments
- **v12.2** (2026-11-29) Connection collection now buckets by pid + settled "module scanning does not slow it down"
- **v12.1** (2026-11-29) One snapshot per round: a sampling round takes the process / driver / connection tables only once
- **v12.0** (2026-11-29) The truth about autostart on boot (it did start, then died silently after one round) + health-check action -Action Ensure
- **v11.9** (2026-11-29) Log paths changed to "auto-discovery + local cache"; ini files no longer hard-code absolute paths
- **v11.8** (2026-11-29) Location lookup now goes through a curl child process (the monitor was once killed by a native .NET Sockets crash)
- **v11.7** (2026-11-29) [3] expands "accelerated game / node / server / egress / probe" per vendor
- **v11.6** (2026-11-29) Conclusions listed per vendor too (several accelerators at once) + restored the per-vendor table in Show-Status
- **v11.5** (2026-11-29) "Auto-discovered logs" now lists only those still missing an adapter; log candidates also accept *.txt
- **v11.4** (2026-11-29) Each accelerator / VPN is listed separately when several are present at once
- **v11.3** (2026-11-29) Unauthorized VPN adapters are no longer taken as "accelerator accelerating"
- **v11.2** (2026-11-29) Suspect processes: parent process chain + module path attribution + distinguishing "accelerator / VPN"
- **v11.1** (2026-11-29) Fixed "another vendor's log mistaken for its own" + local proxy downgraded to weak evidence
- **v11.0** (2026-11-29) Suspect processes changed to "one strong signal / two weak signals", plus Xiaoyao accelerator support (vendor #16)
- **v10.9** (2026-11-29) "Suspect accelerator process" changed from a pure name whitelist to multi-signal evidence
- **v10.8** (2026-11-29) TM accelerator support (vendor #15, same jsqsdk stack as AK / TT Voice)
- **v10.7** (2026-11-29) "Egress congestion" split from "egress packet loss" + status page hints "accelerating but probing goes direct"
- **v10.6** (2026-11-29) Fixed two distortions in the "verdict": rounds that are all 0 no longer count as normal + local replies inside the tunnel are recognized
- **v10.5** (2026-11-29) CSV gains column 21 "probe path": each round measures whether packets go through the tunnel or direct
- **v10.4** (2026-11-29) Fixed "monitor dies quietly after a reboot" + CC process not recognized
- **v10.3** (2026-11-29) CC accelerator support (vendor #14) + region server shown separately
- **v10.2** (2026-11-28) `[6] 探测加速器` now spells out why Waixingzai has no adapter
- **v10.1** (2026-11-28) The "memory" line now shows working set and private memory together
- **v10.0** (2026-11-28) TT Voice accelerator support (vendor #13; same jsqsdk engine as AK)
- **v9.9** (2026-11-28) Xianniu accelerator support (vendor #12, the friendliest logs of the bunch)
- **v9.8** (2026-11-28) AK accelerator support (vendor #11, the most complete fields)
- **v9.7** (2026-11-28) Adapter list aligned + UU no longer falsely reports "logs not found"
- **v9.6** (2026-11-28) Xiaoheihe support (vendor #10, LSP + driver filter type)
- **v9.5** (2026-11-28) Xunyou support (vendor #9) + two general fixes
- **v9.4** (2026-11-28) Adapters gain a "helper process criterion"; UU process mode is now decidable
- **v9.3** (2026-11-28) Connection-type criterion (an extra layer, logs remain primary)
- **v9.2** (2026-11-28) Added Youbangbang adapter (vendor #7)
- **v9.2** (2026-11-28) Note: Youbangbang accelerating the "game itself" triggers EAAntiCheat [4]
- **v9.1** (2026-11-28) Autostart on boot / restore after shutdown (off by default)
- **v9.0** (2026-11-28) Inferred-node table marks "process + type"
- **v8.9** (2026-11-28) Adapters support a "second log"
- **v8.8** (2026-11-28) Inferred nodes count game processes only (the accelerator's own connections are excluded)
- **v8.7** (2026-11-27) Geili support working end to end (log format differences + driver conflict characterized)
- **v8.6** (2026-11-27) Region server (HK server / campus-network-only) gets its own column + report gains a "by region server" table
- **v8.5** (2026-11-27) Fixed "UI clearly open yet shown as headless" (Electron multi-process was deduplicated away)
- **v8.4** (2026-11-27) Xunlei switched to app logs → manually picked node names are now readable (+ Geili in sync)
- **v8.3** (2026-11-27) Adapted Xunlei (+ Geili, same origin) + for large logs read only the session section + fixed the `region` key never taking effect
- **v8.2** (2026-11-27) Retracted a conclusion I got wrong myself: Qiyou does not set stale
- **v8.1** (2026-11-27) Fixed "accelerating yet no takeover signs seen" + accelerator note wraps flush left
- **v8.0** (2026-11-27) Rewrote Qiyou rules around real acceleration sessions + new "log stopped updating" verdict
- **v7.9** (2026-11-27) Qiyou status support (three states) + logs readable even when exclusively locked
- **v7.8** (2026-11-27) Qiyou / Waixingzai added to the recognition list (12 → 14 vendors displayable)
- **v7.7** (2026-11-27) · Inferred-node table changed to "one IP per line" + restored the node IP missing from the header
- **v7.6** (2026-11-27) · Inferred nodes stored per IP in the CSV + report gains an "inferred node" column and a "real egress IP" row
- **v7.5** (2026-11-27) · Fixed "still shows Running·WFP type after the accelerator is closed"
- **v7.4** (2026-11-27) Inferred nodes show the raw IP + historical reports flag the old format
- **v7.3** (2026-11-27) Unified verdict criteria + fixed the status fallback + time-slot table carries dates
- **v7.2** (2026-11-27) Documented where location data comes from and its error + unified country names across simplified and traditional
- **v7.1** (2026-11-27) Acceleration method and vendor mode written separately + default routes sorted by total metric
- **v7.0** (2026-11-27) Leishen support + three general improvements
- **v6.7** (2026-11-27) Process state annotations
- **v6.6** (2026-11-27) Tunnel traffic table layout fixed + deduplicated
- **v6.5** (2026-11-27) Acceleration mode annotations + Write-Table fallback
- **v6.4** (2026-11-27) Which path probing takes is now measured + live tunnel traffic
- **v6.3** (2026-11-27) Capability-boundaries section
- **v6.2** (2026-11-27) Inferred nodes
- **v6.1** (2026-11-27) WFP layer + log discovery mismatch
- **v6.0** (2026-11-27) Automatic log discovery (reverse-lookup path from the process)
- **v5.4** (2026-11-27) Memory on the status page + menu alignment
- **v5.3** (2026-11-26) Verdict wording explained + auto-archive on stop + [7] historical reports
- **v5.2** (2026-11-26) Verdict rule fixed for "egress vs dorm AP"
- **v5.1** (2026-11-26) Fixed "[6] and [3] reach different conclusions"
- **v5.0** (2026-11-26) Generic accelerator detection + log adapter layer
- **v4.0** (2026-11-25) Automatic accelerator status detection
- **v3.0** (2026-11-25) Concurrent probing + monospace tables
- **v2.0** (2026-11-24) Basically usable

## Early versions (detailed notes for v2.0 – v4.0)

These three sections used to live in the script's header comments; they are moved here, and the script header keeps only "how to use it".

### v3.0 vs v2.0: probing changed to "fire at the same time" + report aligned by display width

- Probing changed to firing at the same time: v2 first sent 20 packets to the gateway (about 20 seconds), then 20 packets to the public net. The two measurement windows were staggered in time, so
  one momentary hiccup could only be caught by one of them — caught on the public net and missed on the gateway, it was misjudged as "egress congestion" when actually the Wi-Fi last-hop link just stuttered.
  v3 makes every round "send one packet to the gateway and one to the public net in the same millisecond", repeated 20 times at 1-second intervals, so one hiccup hits both targets at once and shows where it stalls.
- The report is now aligned column by column by "display width": Chinese characters are double-width, so padding by character count is bound to misalign;
  and box-drawing characters like `┃` `─` are "ambiguous width" characters in a Chinese console, so a table drawn with them can never align reliably — everything switched to ASCII.

### v4.0: automatic accelerator status detection

- Reads "mode / game name / region / node name / node server / egress IP" from accelerator logs, then cross-checks against "the number of routes via the tunnel gateway":
  route mode installs several hundred tunnel detail routes while process mode installs 0. When the two disagree, the status page states so explicitly — no guessing, no pretending to know.
- The probe target is changeable: command line `-WanIp` > script directory `探测目标.txt` > 223.5.5.5.
- Whether packets actually go through the tunnel or direct is measured with `Find-NetRoute`, not guessed from "is it in route mode".
  Some accelerators' route mode only adds routes for those few dozen game/Steam subnets and leaves the default route untouched, so the address the script uses for IP lookups is not covered and packets still go direct.

### v5.0: making it run on other people's machines too

- Accelerator detection is now three layers, and a missing layer never affects the core function:
  1. **Generic signals (zero config)**: only looks at adapter types, point-to-point prefixes, route inflation, default routes, and system proxy as exposed by Windows.
     Accelerators and VPNs that take over via "virtual adapter + route changes" or "virtual adapter + WFP per-process filtering" all match, with no vendor knowledge needed.
  2. **Log adapters (optional enhancement)**: `加速器适配\*.ini`, one file per vendor, filling in "game name / node / egress IP" — the three things only the accelerator itself knows.
     No ini, log not found, rules not matching — each just means a few missing columns, never affecting monitoring or reporting.
  3. **Fallback**: write "uncertain" when evidence is insufficient, never "not accelerating" — recording "accelerating but unrecognized" as "not accelerating" would completely distort the "accelerated vs direct" comparison in reports.
- The probe target is now a three-level fallback: `-WanIp` > `探测目标.txt` > the first responding one among 223.5.5.5 / 114.114.114.114 / 8.8.8.8 / 1.1.1.1 / 9.9.9.9.
  Networks abroad often cannot reach 223.5.5.5; hard-coding it would fill the whole report with "cannot probe".
- Report gains an "accelerated or not" comparison table (accelerating / not accelerating / uncertain), comparable across vendors.

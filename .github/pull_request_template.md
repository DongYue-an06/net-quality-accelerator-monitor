# 改动说明 / What changed

<!-- 一两句说清「改了什么、为什么改」。对应 issue 请写 Fixes #123。 -->

## 类型 / Type

- [ ] 修 bug（bug fix）
- [ ] 新功能（feature）
- [ ] 新加速器适配器（new adapter）
- [ ] 文档（docs only）
- [ ] 重构 / 性能（refactor / perf）

## 自查清单 / Checklist

> 与 `AGENTS.md` §10 一致。**少打一个勾都别提交。**

- [ ] 语法解析 0 错
      `[void][System.Management.Automation.Language.Parser]::ParseFile('网络质量与加速器监控.ps1',[ref]$null,[ref]$err)`
- [ ] `PSScriptAnalyzer` 恰好 **11 条**基线（`PSAvoidUsingWriteHost`×4 / `PSReviewUnusedParameter`×5 / `PSUseShouldProcessForStateChangingFunctions`×2）
- [ ] `.ps1` 是 UTF-8 **带 BOM** + CRLF；`.bat` 是 GBK；`.md` 无 BOM + CRLF
- [ ] 没有新增绝对路径 / 个人信息（用户名、机器名、私有目录、内网 IP）
- [ ] 没有加 `PSScriptAnalyzerSettings.psd1` 之类的配置文件去压警告
- [ ] 后台监控已重启（`-Action Stop` → `-Action Start`），并跑通一次 `-Action Status`
- [ ] `项目记录.md` 加了四段式条目（改了什么 / 为什么改 / 怎么验证的 / 结果），`CHANGELOG.md` 跟着更新
- [ ] 改的是**用户点名的那个项目**，没有顺手改同目录下别的项目

## 新适配器额外要求 / For a new adapter

- [ ] 本机真实加速过一次，并记录了「开始 / 停止」两个时间点
- [ ] 正则逐条验过命中数与捕获值（不是「看起来对」）
- [ ] **两向验证**都做过：加速中显示 `加速中·<厂商>`，停止后显示 `未加速·<厂商>在跑`
- [ ] `README.md` 的支持表加了一行；`加速器适配指南.md` 的经验速查表加了一行

## 验证证据 / Evidence

<!-- 贴 `-Action Status` / `-Action Report` 的关键片段（已脱敏）。没有证据的 PR 会被要求补。 -->

```text

```

## 说明 / Notes

<!-- 有取舍、有风险、有已知缺陷，写在这里，别藏着。 -->

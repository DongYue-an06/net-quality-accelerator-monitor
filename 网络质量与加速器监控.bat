@echo off
chcp 936 >nul
cd /d "%~dp0"
title 网络质量与加速器监控

:menu
cls
echo ==================================================
echo        网络质量与加速器监控
echo ==================================================
set "APPVER=?"
for /f "usebackq tokens=2 delims='" %%v in (`findstr /b /c:"$AppVersion" "%~dp0网络质量与加速器监控.ps1"`) do set "APPVER=%%v"
echo        作者：冬月 ^& DSH        版本 %APPVER%
echo.
echo    [1]   开始监控      后台运行，关掉窗口也不停
echo    [2]   停止监控      会顺手把当前报告存档
echo    [3]   查看状态      含加速器状态、内存
echo    [4]   生成分析报告  含判定词说明
echo    [5]   设置探测目标  默认 223.5.5.5
echo    [6]   探测加速器    看认不认得出你用的加速器 / VPN
echo    [7]   查看历史报告  翻看每次停止时自动存的报告
echo    [8]   开机自启      关机重启后自动恢复采样（默认关）
if exist "%~dp0诊断工具\清理诊断任务.ps1" echo    [9]   清理诊断任务  删掉诊断用计划任务（本机专属，开源版没有）
echo    [0]   退出
echo.
echo   当前探测目标:
echo.
if exist "%~dp0探测目标.txt" (set /p cur=<"%~dp0探测目标.txt") else (set "cur=223.5.5.5")
echo      %cur%
echo.
set "ch="
set /p "ch=请输入数字后回车: "
if not "%ch%"=="0" if not "%ch%"=="" echo.
if not "%ch%"=="0" if not "%ch%"=="" echo    脚本加载需要时间，请耐心等待~
if not "%ch%"=="0" if not "%ch%"=="" echo.

if "%ch%"=="1" powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0网络质量与加速器监控.ps1" -Action Start
if "%ch%"=="2" powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0网络质量与加速器监控.ps1" -Action Stop
if "%ch%"=="3" powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0网络质量与加速器监控.ps1" -Action Status
if "%ch%"=="4" powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0网络质量与加速器监控.ps1" -Action Report
if "%ch%"=="5" goto settarget
if "%ch%"=="6" powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0网络质量与加速器监控.ps1" -Action Detect
if "%ch%"=="7" powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0网络质量与加速器监控.ps1" -Action History
if "%ch%"=="8" powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0网络质量与加速器监控.ps1" -Action Autostart
if "%ch%"=="9" if exist "%~dp0诊断工具\清理诊断任务.ps1" powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0诊断工具\清理诊断任务.ps1"
if "%ch%"=="0" exit /b

echo.
pause
goto menu

:settarget
cls
echo ==================================================
echo               设置探测目标
echo ==================================================
echo.
echo   探测目标 = 用来代表「公网」的那个 IP。要能响应 ping。
echo.
echo   默认 223.5.5.5（阿里 DNS，最稳，代表「校园出口」）
echo   填游戏服务器 IP 可以测到那台服务器的延迟，
echo   但很多游戏服务器回绝 ping，会显示「无法探测」。
echo.
set "ip="
set /p "ip=输入 IP（直接回车 = 恢复默认 223.5.5.5）: "
if "%ip%"=="" (echo 223.5.5.5>"%~dp0探测目标.txt") else (echo %ip%>"%~dp0探测目标.txt")
echo.
echo   已保存。
echo.
pause
goto menu
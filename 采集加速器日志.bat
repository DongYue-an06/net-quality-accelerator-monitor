@echo off
chcp 936 >nul
title 加速器日志采集
cd /d "%~dp0"
echo.
echo    ========== 加速器日志采集器 ==========
echo.
echo    现在开始守着加速器安装目录里的日志（根目录自动探测，不用手填路径）。
echo.
echo    你只要做一件事：
echo        打开一个加速器 -^> 加速一个游戏 -^> 等 20 秒 -^> 停止/关掉
echo        然后换下一家，重复。
echo.
echo    每家的新日志会自动记下来，你什么都不用管。
echo    采完直接关这个窗口，结果在  日志采样\  目录里。
echo.
echo    建议顺序：先挑你真会用的几家，不用 13 家一次跑完。
echo.
pause
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0采集加速器日志.ps1"
echo.
echo    采集已结束，结果在  日志采样\  目录。
pause
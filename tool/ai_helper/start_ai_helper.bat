@echo off
title Troop Manager AI helper
cd /d "%~dp0"
if not exist node_modules (
  echo Installing the AI helper for the first time. This takes a minute.
  call npm install --no-audit --no-fund
)
node ai_helper.mjs
echo.
echo The AI helper stopped. Press any key to close this window.
pause >nul

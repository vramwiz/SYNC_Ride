@echo off
setlocal

rem Copyright (c) 2026 VRAM no Majutsushi
rem SPDX-License-Identifier: GPL-3.0-only
rem Package the Release AUF2 and its illustrated documentation. Refresh the catalog hash.
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%~dp0make_release_zip.ps1" %*
set "packageExitCode=%errorlevel%"
exit /b %packageExitCode%

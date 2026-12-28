@echo off
rem Makes the game from this folder: build\Empire\Empire.exe. Double-click it.
rem You need nothing installed: what is missing is downloaded once (about 110 MB).
rem   build_game.bat nowait     does not ask anything at the end
title Building Empire
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0tools\build_game.ps1"
if errorlevel 1 (
	echo.
	echo The game was NOT built. The reason is above.
	if /i not "%~1"=="nowait" pause
	exit /b 1
)
if /i "%~1"=="nowait" exit /b 0
echo.
choice /c YN /m "Start the game now"
if errorlevel 2 exit /b 0
start "" "%~dp0build\Empire\Empire.exe"

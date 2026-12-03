@echo off
setlocal
rem Run Warehouse RFID Simulator with Godot 4.
rem Godot lookup order: GODOT env var, "godot" on PATH, winget install folder.

set "PROJECT=%~dp0game"

if defined GODOT if exist "%GODOT%" goto run

for %%G in (godot.exe godot) do (
    for /f "delims=" %%P in ('where %%G 2^>nul') do (
        set "GODOT=%%P"
        goto run
    )
)

for /f "delims=" %%P in ('dir /b /s "%LOCALAPPDATA%\Microsoft\WinGet\Packages\Godot_v4*_win64.exe" 2^>nul ^| findstr /v /i console') do (
    set "GODOT=%%P"
    goto run
)

echo Khong tim thay Godot 4.
echo Cai bang lenh:  winget install GodotEngine.GodotEngine
echo hoac dat bien moi truong GODOT tro toi file Godot_v4.x_win64.exe
pause
exit /b 1

:run
start "" "%GODOT%" --path "%PROJECT%"

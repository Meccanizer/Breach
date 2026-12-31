@echo off
setlocal
cd /d "%~dp0"

if not defined GODOT_EXE if exist "%USERPROFILE%\Downloads\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe" set "GODOT_EXE=%USERPROFILE%\Downloads\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe"
if not defined GODOT_EXE set "GODOT_EXE=godot"
if exist "%GODOT_EXE%" goto :play
where "%GODOT_EXE%" >nul 2>&1
if errorlevel 1 (
    echo ERROR: Godot 4.8 was not found.
    echo Add Godot to PATH or set GODOT_EXE to the full path of its executable.
    pause
    exit /b 1
)

:play
rem A pull can change lightmap atlases and their UV assignments at the same time.
echo Refreshing game assets...
"%GODOT_EXE%" --headless --editor --path "%~dp0game" --import
if errorlevel 1 (
    echo Asset import failed. Check the Godot output above.
    pause
    exit /b 1
)
"%GODOT_EXE%" --path "%~dp0game" -- %*
if errorlevel 1 (
    echo Game exited with an error.
    pause
    exit /b 1
)

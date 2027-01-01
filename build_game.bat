@echo off
setlocal
cd /d "%~dp0"

echo Building Breach for Windows...

if not defined GODOT_EXE if exist "%USERPROFILE%\Downloads\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe" set "GODOT_EXE=%USERPROFILE%\Downloads\Godot_v4.8-stable_win64.exe\Godot_v4.8-stable_win64_console.exe"
if not defined GODOT_EXE set "GODOT_EXE=godot"
if exist "%GODOT_EXE%" goto :godot_found
where "%GODOT_EXE%" >nul 2>&1
if errorlevel 1 (
    echo ERROR: Godot 4.8 was not found.
    echo Add Godot to PATH or set GODOT_EXE to the full path of its executable.
    goto :fail
)

:godot_found
if not exist "extension\godot-cpp\SConstruct" goto :debug_export
where scons >nul 2>&1
if errorlevel 1 (
    if exist ".venv\Scripts\scons.exe" (
        set "SCONS=%~dp0.venv\Scripts\scons.exe"
    ) else (
        goto :debug_export
    )
) else (
    set "SCONS=scons"
)

echo Compiling the native extension and core tests...
call "%SCONS%" target=template_release
if errorlevel 1 goto :fail
set "EXPORT_MODE=--export-release"
goto :import

:debug_export
if not exist "game\bin\core.windows.template_debug.x86_64.dll" (
    echo ERROR: The debug DLL is missing, and the native build tools are unavailable.
    echo Populate extension\godot-cpp and install SCons and a C++17 compiler.
    goto :fail
)
echo Native build tools are unavailable. Reusing the existing debug DLL.
echo Changes to C++ source will not be included in this build.
set "EXPORT_MODE=--export-debug"

:import
echo Importing game assets...
"%GODOT_EXE%" --headless --editor --path "%~dp0game" --import
if errorlevel 1 goto :fail

if not exist "build\player-new" mkdir "build\player-new"
if not exist "build\player-new" goto :fail
echo Exporting the Windows game...
"%GODOT_EXE%" --headless --path "%~dp0game" %EXPORT_MODE% "Windows" "%~dp0build\player-new\BreachGame.exe"
if errorlevel 1 goto :fail

echo.
echo Build complete: build\player-new\BreachGame.exe
echo Keep the exported files together when distributing the game.
pause
exit /b 0

:fail
echo.
echo Build failed. Check the messages above and install the missing prerequisites.
pause
exit /b 1

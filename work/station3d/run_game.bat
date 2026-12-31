@echo off
rem 失序氣象站 3D（Godot 4.6）啟動腳本：雙擊即可。
setlocal
set "PROJ=%~dp0"
if "%PROJ:~-1%"=="\" set "PROJ=%PROJ:~0,-1%"
set "GODOT=%PROJ%\..\..\.local-tools\godot-4.6-e5bf42f6\Godot_v4.6-stable_win64.exe"
if not exist "%GODOT%" (
  echo [station3d] Godot 4.6 not found at:
  echo   %GODOT%
  echo.
  echo Edit run_game.bat and set GODOT to your Godot 4.6 executable,
  echo or import %PROJ%\project.godot in the Godot editor and press F5.
  pause
  exit /b 1
)
start "" "%GODOT%" --path "%PROJ%" %*

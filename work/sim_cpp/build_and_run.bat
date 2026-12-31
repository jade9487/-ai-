@echo off
setlocal
set PATH=C:\msys64\ucrt64\bin;%PATH%
if not exist C:\msys64\tmp mkdir C:\msys64\tmp
set TEMP=C:\msys64\tmp
set TMP=C:\msys64\tmp
echo [1/2] Compiling sim_arena.cpp (-O3 -std=c++20)...
g++ -O3 -std=c++20 -Wall -Wextra -o "%~dp0sim_arena.exe" "%~dp0sim_arena.cpp"
if errorlevel 1 exit /b 1
echo [2/2] Running 200-match benchmark (100 per Hunter)...
"%~dp0sim_arena.exe" 100

@echo off
rem Opens the global campaign map in stock Godot 4.7 (no Defilade needed). Double-click to play.
rem Optional: set GODOT_GUI to your Godot 4.7 .exe; options after the file name, e.g. "Campaign map.bat" --player RUS
setlocal
set "GD=%GODOT_GUI%"
if not "%GD%"=="" if exist "%GD%" goto run
set "GD="
for %%G in (godot.exe Godot_v4.7-stable_win64.exe) do if not defined GD set "GD=%%~$PATH:G"
if defined GD goto run
echo Godot 4.7 not found. Get it from https://godotengine.org/download and set GODOT_GUI to the .exe path.
pause
exit /b 1
:run
start "" "%GD%" --path "%~dp0mod\gc_campaign" --script res://ui/gc_standalone.gd -- %*

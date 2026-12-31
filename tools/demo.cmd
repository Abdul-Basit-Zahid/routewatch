@echo off
rem Before a demo, with the phone on its cable: starts the AI model and the booking server
rem and lets the phone reach both. Keep this window open.
set ADB=%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe
start "AI model" /min ollama serve
"%ADB%" -d reverse tcp:11434 tcp:11434
"%ADB%" -d reverse tcp:8090 tcp:8090
cd /d "%~dp0.."
dart run server/main.dart
pause

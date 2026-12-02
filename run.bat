@echo off
REM LIBRORA - start the local server and open the dashboard in your browser
cd /d "%~dp0backend"
if not exist ".venv\Scripts\python.exe" (
  echo Run setup.bat first.
  pause & exit /b 1
)
".venv\Scripts\python.exe" app.py
pause

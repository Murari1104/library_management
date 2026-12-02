@echo off
REM ======================================================================
REM  LIBRORA - one-time setup for Windows
REM  1. creates a Python virtual environment in backend\.venv
REM  2. installs Flask, pyodbc, python-dotenv
REM  3. finds your SQL Server and writes backend\.env
REM  4. creates the LibraryManagement database with sample data
REM ======================================================================
setlocal
cd /d "%~dp0"
echo.
echo  === LIBRORA setup ===
echo.

where python >nul 2>nul
if errorlevel 1 (
  echo  [X] Python was not found. Install Python 3.10+ from https://www.python.org/downloads/
  echo      and tick "Add python.exe to PATH" during installation. Then run setup.bat again.
  pause & exit /b 1
)

if not exist "backend\.venv\Scripts\python.exe" (
  echo  [1/4] Creating virtual environment...
  python -m venv backend\.venv || goto :fail
) else (
  echo  [1/4] Virtual environment already exists.
)

echo  [2/4] Installing Python packages...
"backend\.venv\Scripts\python.exe" -m pip install --quiet --upgrade pip
REM Offline first (bundled wheels in backend\wheels), then online as a fallback
"backend\.venv\Scripts\python.exe" -m pip install --quiet --no-index --find-links backend\wheels -r backend\requirements.txt || "backend\.venv\Scripts\python.exe" -m pip install --quiet -r backend\requirements.txt || goto :fail

cd backend
if not exist ".env" copy ".env.example" ".env" >nul

echo  [3/4] Looking for SQL Server...
".venv\Scripts\python.exe" init_db.py --detect || goto :fail

echo.
echo  [4/4] Creating the LibraryManagement database (sample data included)...
".venv\Scripts\python.exe" init_db.py --reset || goto :fail

echo.
echo  Setup complete! Start the app any time with run.bat
echo.
pause
exit /b 0

:fail
echo.
echo  Setup stopped because of the error above. See README.md, section "Troubleshooting".
pause
exit /b 1

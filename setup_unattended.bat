@echo off
REM ======================================================================
REM  LIBRORA - unattended setup (no questions asked).
REM  Same steps as setup.bat, but recreates the database without asking
REM  and writes everything to setup_log.txt. Useful for automated installs.
REM ======================================================================
cd /d "%~dp0"
call :main > setup_log.txt 2>&1
echo EXITCODE = %ERRORLEVEL% >> setup_log.txt
exit /b

:main
echo === LIBRORA unattended setup %DATE% %TIME% ===
echo --- Python installations found ---
where python 2>nul
where python3 2>nul
py -0p 2>nul
echo ----------------------------------
set "PY="
for %%C in ("py -3" "python" "python3") do (
  if not defined PY (
    %%~C -c "import sys; assert sys.version_info >= (3, 9)" >nul 2>nul && set "PY=%%~C"
  )
)
if not defined PY (
  for /d %%D in ("%LOCALAPPDATA%\Programs\Python\Python3*") do (
    if not defined PY if exist "%%D\python.exe" set "PY="%%D\python.exe""
  )
)
if not defined PY (
  echo [X] No working Python 3.9+ found. Install Python 3.10+ from python.org with "Add to PATH" ticked.
  exit /b 1
)
echo Python launcher: %PY%
%PY% --version || exit /b 1
if not exist "backend\.venv\Scripts\python.exe" (
  echo [1/4] Creating virtual environment...
  %PY% -m venv backend\.venv || exit /b 1
)
echo [2/4] Installing packages...
REM Offline first (bundled wheels in backend\wheels), then online as a fallback
"backend\.venv\Scripts\python.exe" -m pip install --disable-pip-version-check -q --no-index --find-links backend\wheels -r backend\requirements.txt || "backend\.venv\Scripts\python.exe" -m pip install --disable-pip-version-check -q -r backend\requirements.txt || exit /b 1
"backend\.venv\Scripts\python.exe" -c "import pyodbc; print('ODBC drivers:', pyodbc.drivers())"
cd backend
if not exist ".env" copy ".env.example" ".env" >nul
echo [3/4] Detecting SQL Server...
".venv\Scripts\python.exe" init_db.py --detect || exit /b 1
echo [4/4] Creating database...
".venv\Scripts\python.exe" init_db.py --reset --yes || exit /b 1
echo SETUP OK
exit /b 0

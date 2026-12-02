@echo off
cd /d "%~dp0"
echo test > wheel_test_log.txt
python -m venv "%TEMP%\lb_wheeltest" >> wheel_test_log.txt 2>&1
"%TEMP%\lb_wheeltest\Scripts\python.exe" -m pip install --no-index --find-links backend\wheels -r backend\requirements.txt >> wheel_test_log.txt 2>&1
echo PIP_EXIT = %ERRORLEVEL% >> wheel_test_log.txt
"%TEMP%\lb_wheeltest\Scripts\python.exe" -c "import flask, pyodbc, dotenv; print(\"IMPORT_OK\", pyodbc.drivers())" >> wheel_test_log.txt 2>&1

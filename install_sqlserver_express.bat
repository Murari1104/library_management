@echo off
REM Installs Microsoft SQL Server 2022 Express (free) with winget and logs to install_sql_log.txt
cd /d "%~dp0"
echo === %DATE% %TIME% === > install_sql_log.txt
where winget >> install_sql_log.txt 2>&1
winget --version >> install_sql_log.txt 2>&1
winget install --id Microsoft.SQLServer.2022.Express -e --silent --accept-package-agreements --accept-source-agreements --disable-interactivity >> install_sql_log.txt 2>&1
echo WINGET_EXIT = %ERRORLEVEL% >> install_sql_log.txt
echo DONE %TIME% >> install_sql_log.txt

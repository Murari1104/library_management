@echo off
cd /d "%~dp0"
set LOG=push_log.txt
echo === %DATE% %TIME% === > %LOG%
where git >> %LOG% 2>&1 || (echo NO_GIT >> %LOG% & exit /b 1)
git --version >> %LOG% 2>&1
if not exist ".git" git init -b main >> %LOG% 2>&1
git config user.name "Murari" >> %LOG% 2>&1
git config user.email "Murari1104@users.noreply.github.com" >> %LOG% 2>&1
git remote remove origin >/dev/null 2>&1
git remote add origin https://github.com/Murari1104/library_management.git >> %LOG% 2>&1
git fetch origin main >> %LOG% 2>&1 || (echo FETCH_FAILED >> %LOG% & exit /b 1)
git reset --soft origin/main >> %LOG% 2>&1
git add -A >> %LOG% 2>&1
git status --short >> %LOG% 2>&1
git commit -q -m "LIBRORA: SQL Server reading analytics dashboard (project, README, guide, CLAUDE.md)" >> %LOG% 2>&1
git push -u origin main >> %LOG% 2>&1
echo PUSH_EXIT = %ERRORLEVEL% >> %LOG%
git log --oneline -3 >> %LOG% 2>&1

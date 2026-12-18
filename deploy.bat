@echo off
set "GIT=C:\Program Files\Git\cmd\git.exe"
cd /d "%~dp0"

echo [1/3] Getting latest job data from GitHub...
"%GIT%" checkout -- jobs.js company_cache.json detail_cache.json 2>nul
"%GIT%" pull --rebase --autostash origin main
if errorlevel 1 goto fail

powershell -NoProfile -Command "$s=Get-Date -Format yyyyMMddHHmmss; $t=[IO.File]::ReadAllText('index.html'); [IO.File]::WriteAllText('index.html', ($t -replace '\?v=\d+', ('?v='+$s)))"
echo [2/3] Saving your page changes (jobs.js and cache files are skipped)...
"%GIT%" add -A -- . ":(exclude)jobs.js" ":(exclude)company_cache.json" ":(exclude)detail_cache.json"
"%GIT%" diff --cached --quiet
if not errorlevel 1 (
  echo Nothing to upload.
  goto end
)
set "MSG=%~1"
if "%MSG%"=="" set "MSG=page update"
"%GIT%" commit -m "%MSG%"

echo [3/3] Uploading to GitHub...
"%GIT%" push origin main
if errorlevel 1 goto fail

echo.
echo Done. The phone page updates in 1-2 minutes.
goto end

:fail
echo.
echo An error occurred. Check the messages above.
:end
pause
@echo off
cd /d "%~dp0"
echo ============================================
echo  GitHub first login and push
echo  When the browser asks, click Authorize.
echo ============================================
"C:\Program Files\Git\cmd\git.exe" push -u origin main
echo.
echo If you see "main to main" above, it worked.
pause
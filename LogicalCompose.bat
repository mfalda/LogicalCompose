@echo off
rem Starts LogicalCompose; accepts an .lcp project as argument.
rem Uses the swipl-win of the PATH or, if there is none, the one whose folder
rem the installer of SWI-Prolog wrote in the registry, for this user or for all.
set "SWIPL=swipl-win.exe"
where swipl-win.exe >nul 2>nul && goto run
for %%k in (HKLM HKCU) do for /f "tokens=2,*" %%a in ('reg query "%%k\SOFTWARE\SWI\Prolog" /v home 2^>nul') do if exist "%%b\bin\swipl-win.exe" set "SWIPL=%%b\bin\swipl-win.exe"
if exist "%SWIPL%" goto run
echo LogicalCompose needs SWI-Prolog, and swipl-win.exe was not found.
echo Install it from https://www.swi-prolog.org or, if you have it, add its
echo "bin" folder to the PATH.
pause
exit /b 1
:run
start "" "%SWIPL%" -Depilog=false "%~dp0start.pl" %*

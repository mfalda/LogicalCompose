@echo off
rem Starts LogicalCompose; accepts an .lcp project as argument.
start "" "H:\Linguaggi\SWI-Prolog\bin\swipl-win.exe" -Depilog=false "%~dp0start.pl" %*

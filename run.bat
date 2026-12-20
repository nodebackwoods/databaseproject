@ECHO OFF
REM =====================================================================
REM  run.bat - build and run the console application.
REM
REM  Usage:
REM     run.bat                interactive menu
REM     run.bat --demo         print equipment and active rentals, exit
REM     run.bat --selftest     run 12 acceptance scenarios
REM
REM  Requires: .NET SDK 8.0. Database must be deployed first:
REM     db\setup_db.bat
REM =====================================================================
SETLOCAL

SET "DOTNET=dotnet"
WHERE dotnet >NUL 2>&1
IF ERRORLEVEL 1 SET "DOTNET=C:\Program Files\dotnet\dotnet.exe"

PUSHD "%~dp0src\EquipmentRental"

ECHO Building...
"%DOTNET%" build -v q --nologo
IF ERRORLEVEL 1 GOTO :fail

ECHO.
"%DOTNET%" run --no-build -- %*

POPD
ENDLOCAL
EXIT /B 0

:fail
ECHO ERROR: build failed. Check that .NET SDK 8.0 is installed.
POPD
ENDLOCAL
EXIT /B 1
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
SET "RC=%ERRORLEVEL%"

POPD
IF "%RC%"=="0" GOTO :ok
ECHO.
ECHO Application exit code: %RC%.
ECHO Run "db\check_env.bat" to check the environment.
ECHO Waiting 8 seconds so the message can be read...
ping -n 9 127.0.0.1 >NUL
ENDLOCAL
EXIT /B %RC%

:ok
ENDLOCAL
EXIT /B 0

:fail
ECHO.
ECHO ERROR: build failed. Check that .NET SDK 8.0 is installed:
ECHO   https://dotnet.microsoft.com/download/dotnet/8.0
POPD
ECHO Waiting 8 seconds so the message can be read...
ping -n 9 127.0.0.1 >NUL
ENDLOCAL
EXIT /B 1

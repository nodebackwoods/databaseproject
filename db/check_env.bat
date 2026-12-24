@ECHO OFF
REM =====================================================================
REM  check_env.bat - diagnose the environment before deploying.
REM
REM  Checks: .NET SDK, sqlcmd, SQL Server services, instances,
REM  login (SQL or Windows), database presence.
REM
REM  Usage:
REM     db\check_env.bat
REM     set SQL_PASSWORD=Passw0rd! & db\check_env.bat
REM
REM  ASCII-only on purpose, like setup_db.bat.
REM =====================================================================
SETLOCAL

CHCP 65001 >NUL

IF "%SQL_SERVER%"==""   SET SQL_SERVER=.\SQLEXPRESS
IF "%SQL_USER%"==""     SET SQL_USER=sa

ECHO ====================================================================
ECHO  Diagnostics for EquipmentRental
ECHO ====================================================================
ECHO.

REM ------------------------------------------------------------------ .NET
ECHO [1] .NET SDK
WHERE dotnet >NUL 2>&1
IF ERRORLEVEL 1 GOTO :dotnet_alt
dotnet --version
IF ERRORLEVEL 1 GOTO :dotnet_bad
GOTO :sqlcmd
:dotnet_alt
IF EXIST "C:\Program Files\dotnet\dotnet.exe" GOTO :dotnet_exe
ECHO   NOT FOUND. Install .NET SDK 8:
ECHO   https://dotnet.microsoft.com/download/dotnet/8.0
GOTO :sqlcmd
:dotnet_exe
ECHO   found: C:\Program Files\dotnet\dotnet.exe
"C:\Program Files\dotnet\dotnet.exe" --version
GOTO :sqlcmd
:dotnet_bad
ECHO   dotnet is present but does not run. Reinstall .NET SDK 8.

REM ---------------------------------------------------------------- sqlcmd
:sqlcmd
ECHO.
ECHO [2] sqlcmd
WHERE sqlcmd >NUL 2>&1
IF ERRORLEVEL 1 GOTO :sqlcmd_alt
SET "SQLCMD=sqlcmd"
ECHO   found in PATH
GOTO :services
:sqlcmd_alt
SET "SQLCMD=C:\Program Files\Microsoft SQL Server\Client SDK\ODBC\170\Tools\Binn\SQLCMD.EXE"
IF EXIST "%SQLCMD%" GOTO :sqlcmd_exe
ECHO   NOT FOUND. Install SQL Server Express (includes sqlcmd):
ECHO   https://www.microsoft.com/en-us/sql-server/sql-server-downloads
SET "SQLCMD="
GOTO :services
:sqlcmd_exe
ECHO   found: %SQLCMD%

REM -------------------------------------------------------------- services
:services
ECHO.
ECHO [3] SQL Server services
powershell -NoProfile -Command "Get-Service | Where-Object { $_.Name -like 'MSSQL*' -or $_.Name -like 'SQLBrowser' } | ForEach-Object { '   {0,-26} {1}' -f $_.Name, $_.Status }"
ECHO.
ECHO [4] Registered instances
powershell -NoProfile -Command "$k='HKLM:\SOFTWARE\Microsoft\Microsoft SQL Server\Instance Names\SQL'; if (Test-Path $k) { (Get-ItemProperty $k).PSObject.Properties | Where-Object { $_.Name -notlike 'PS*' } | ForEach-Object { '   ' + $_.Name + ' -> ' + $_.Value } } else { '   no instances registered' }"

IF "%SQLCMD%"=="" GOTO :manual
IF "%SQLCMD%"=="sqlcmd" GOTO :havecmd

REM ------------------------------------------------------------ connection
:havecmd
ECHO.
ECHO [5] Connection to %SQL_SERVER%
IF "%SQL_PASSWORD%"=="" GOTO :win_conn
ECHO   login: %SQL_USER% (SQL authentication)
"%SQLCMD%" -S %SQL_SERVER% -U %SQL_USER% -P %SQL_PASSWORD% -C -l 5 -h -1 -W -Q "SET NOCOUNT ON; SELECT '   connected as ' + SUSER_SNAME() + ', server ' + CAST(SERVERPROPERTY('ProductVersion') AS NVARCHAR(50));" 2>&1
IF ERRORLEVEL 1 GOTO :sql_fail
GOTO :db
:sql_fail
ECHO   SQL login failed. You can try Windows authentication instead:
ECHO       set SQL_PASSWORD=
ECHO       db\check_env.bat
GOTO :db
:win_conn
ECHO   login: Windows authentication (SQL_PASSWORD is not set)
"%SQLCMD%" -S %SQL_SERVER% -E -C -l 5 -h -1 -W -Q "SET NOCOUNT ON; SELECT '   connected as ' + SUSER_SNAME() + ', server ' + CAST(SERVERPROPERTY('ProductVersion') AS NVARCHAR(50));" 2>&1
IF ERRORLEVEL 1 GOTO :win_fail
GOTO :db
:win_fail
ECHO   Windows login failed. Check the service and the server name:
ECHO       Get-Service 'MSSQL$SQLEXPRESS'
ECHO       set SQL_SERVER=.\SQLEXPRESS

:db
ECHO.
ECHO [6] Database EquipmentRental
IF "%SQL_PASSWORD%"=="" GOTO :db_win
"%SQLCMD%" -S %SQL_SERVER% -U %SQL_USER% -P %SQL_PASSWORD% -C -l 5 -h -1 -W -Q "SET NOCOUNT ON; IF DB_ID(N'EquipmentRental') IS NULL SELECT '   NOT FOUND - run db\setup_db.bat' ELSE SELECT '   found';" 2>&1
GOTO :done
:db_win
"%SQLCMD%" -S %SQL_SERVER% -E -C -l 5 -h -1 -W -Q "SET NOCOUNT ON; IF DB_ID(N'EquipmentRental') IS NULL SELECT '   NOT FOUND - run db\setup_db.bat' ELSE SELECT '   found';" 2>&1
GOTO :done

:manual
ECHO.
ECHO   sqlcmd not found, connection check skipped.

:done
ECHO.
ECHO ====================================================================
ECHO  Next steps
ECHO ====================================================================
ECHO  Deploy:  cd db
ECHO           set SQL_PASSWORD=Passw0rd!    (or leave empty for Windows auth)
ECHO           .\setup_db.bat                 (with .\ in PowerShell)
ECHO  Run:     cd ..
ECHO           .\run.bat --selftest
ECHO           .\run.bat --demo
ECHO           .\run.bat
ENDLOCAL
EXIT /B 0

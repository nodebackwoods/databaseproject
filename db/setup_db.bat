@ECHO OFF
REM =====================================================================
REM  setup_db.bat - deploy the EquipmentRental database from scratch.
REM
REM  Requires: SQL Server (Express) and sqlcmd.
REM
REM  Authentication:
REM    - SQL_PASSWORD set    : SQL login (SQL_USER, default sa)
REM    - SQL_PASSWORD not set: Windows authentication (-E)
REM
REM  Override parameters with environment variables:
REM     SQL_SERVER    server, default .\SQLEXPRESS
REM     SQL_USER      login, default sa
REM     SQL_PASSWORD  password (optional; empty = Windows authentication)
REM
REM  Examples:
REM     set SQL_PASSWORD=Passw0rd!
REM     setup_db.bat
REM
REM     setup_db.bat
REM     (uses Windows authentication, no password needed)
REM
REM  NOTE: the file is ASCII-only on purpose: cmd.exe parses .bat in the
REM  OEM code page, so Cyrillic text in batch breaks the parser.
REM  Russian messages are printed by the SQL scripts themselves.
REM =====================================================================
SETLOCAL

CHCP 65001 >NUL

IF "%SQL_SERVER%"==""   SET SQL_SERVER=.\SQLEXPRESS
IF "%SQL_USER%"==""     SET SQL_USER=sa

IF "%SQL_PASSWORD%"=="" GOTO :winauth
SET "AUTH=-U %SQL_USER% -P %SQL_PASSWORD%"
GOTO :haveauth

:winauth
SET "AUTH=-E"
ECHO Using Windows authentication (SQL_PASSWORD is not set).

:haveauth
SET "SQLCMD=sqlcmd"
WHERE sqlcmd >NUL 2>&1
IF ERRORLEVEL 1 SET SQLCMD="C:\Program Files\Microsoft SQL Server\Client SDK\ODBC\170\Tools\Binn\SQLCMD.EXE"

SET "DIR=%~dp0"
SET CONN=-S %SQL_SERVER% %AUTH% -C -I -f 65001

ECHO.
ECHO [1/6] Creating database...
%SQLCMD% %CONN% -b -i "%DIR%00_create_database.sql"
IF ERRORLEVEL 1 GOTO :fail

ECHO [2/6] Creating schema and tables...
%SQLCMD% %CONN% -b -d EquipmentRental -i "%DIR%01_schema.sql"
IF ERRORLEVEL 1 GOTO :fail

ECHO [3/6] Creating stored procedures...
%SQLCMD% %CONN% -b -d EquipmentRental -i "%DIR%02_stored_procedures.sql"
IF ERRORLEVEL 1 GOTO :fail

ECHO [4/6] Loading demo data...
%SQLCMD% %CONN% -b -d EquipmentRental -i "%DIR%03_seed.sql"
IF ERRORLEVEL 1 GOTO :fail

ECHO [5/6] Running acceptance checks (12)...
%SQLCMD% %CONN% -d EquipmentRental -i "%DIR%04_checks.sql" -W -s "|"
IF ERRORLEVEL 1 GOTO :fail

ECHO [6/6] Restoring demo data...
%SQLCMD% %CONN% -b -d EquipmentRental -i "%DIR%99_reset.sql"
IF ERRORLEVEL 1 GOTO :fail

ECHO.
ECHO Done: EquipmentRental is deployed and verified.
ECHO Database is left in the demo state: 12 equipment units, 4 rentals (2 active).
ENDLOCAL
EXIT /B 0

:fail
ECHO.
ECHO ERROR: deployment aborted at the step above.
ECHO Check with db\check_env.bat: SQL Server service, login, database access.
ECHO (pause 8 seconds so the message can be read)
ping -n 9 127.0.0.1 >NUL
ENDLOCAL
EXIT /B 1

# Снятие образцов вывода в docs/samples.
#
# Каждый образец снимается с одного и того же демонстрационного состояния,
# поэтому файлы не зависят друг от друга и от порядка запуска.
#
# Запуск (из корня проекта, там где лежит EquipmentRental.sln):
#   $env:SQL_PASSWORD = "ваш_пароль_sa"
#   powershell -NoProfile -ExecutionPolicy Bypass -File tools\gen_samples.ps1
#
# Требуется: .NET 8 SDK, sqlcmd (SQL Server), развёрнутая база EquipmentRental.

param(
    [string]$Server = ".\SQLEXPRESS",
    [string]$User = "sa",
    [string]$Password = $env:SQL_PASSWORD
)

$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [Text.Encoding]::UTF8

if (-not $Password) {
    throw "Не задан пароль: `$env:SQL_PASSWORD = '<пароль>' или -Password <пароль>"
}

# sqlcmd часто не в PATH — добавляем стандартный каталог клиентских средств.
foreach ($dir in @(
    "C:\Program Files\Microsoft SQL Server\Client SDK\ODBC\170\Tools\Binn",
    "C:\Program Files\Microsoft SQL Server\Client SDK\ODBC\180\Tools\Binn"
)) {
    if (Test-Path $dir) { $env:Path += ";$dir" }
}

if (-not (Get-Command sqlcmd -ErrorAction SilentlyContinue)) {
    throw "Не найден sqlcmd. Установите клиентские средства SQL Server или запустите из 'Командной строки SQL Server'."
}

$root = Split-Path -Parent $PSScriptRoot
$samples = Join-Path $root "docs\samples"
$tmp = Join-Path ([IO.Path]::GetTempPath()) "equipment-rental-samples"
$conn = @("-S", $Server, "-U", $User, "-P", $Password, "-C", "-I", "-d", "EquipmentRental")

New-Item -ItemType Directory -Force -Path $samples | Out-Null
New-Item -ItemType Directory -Force -Path $tmp | Out-Null

function Reset-Db {
    & sqlcmd @conn -i (Join-Path $root "db\99_reset.sql") -f 65001 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "не удалось сбросить БД к демо-состоянию" }
}

function Q([string]$sql) {
    (& sqlcmd @conn -Q "SET NOCOUNT ON; $sql" -h -1 -W).Trim()
}

# Запускает меню с поданным вводом и сохраняет вывод в docs/samples.
function Run-Menu([string]$name, [string]$inputText) {
    $inFile = Join-Path $tmp "sample.in"
    $outFile = Join-Path $samples $name
    [IO.File]::WriteAllText($inFile, $inputText, [Text.UTF8Encoding]::new($false))
    cmd /c "dotnet run --no-build --project src\EquipmentRental < `"$inFile`" > `"$outFile`" 2>&1"
    if ($LASTEXITCODE -ne 0) { throw "меню завершилось с кодом $LASTEXITCODE — файл $name" }
    "  -> $name"
}

Push-Location $root
try {
    # Сборка один раз: дальше приложение запускается с --no-build, это быстрее.
    dotnet build EquipmentRental.sln -v q --nologo | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "сборка не удалась (код $LASTEXITCODE)" }

    # --- 01: самопроверка приложения (12 сценариев через код)
    Reset-Db
    cmd /c "dotnet run --no-build --project src\EquipmentRental -- --selftest > `"$samples\01-selftest.txt`" 2>&1"
    if ($LASTEXITCODE -ne 0) { throw "selftest завершился с кодом $LASTEXITCODE" }
    "  -> 01-selftest.txt"

    # --- 02: демонстрационная выгрузка
    Reset-Db
    cmd /c "dotnet run --no-build --project src\EquipmentRental -- --demo > `"$samples\02-demo.txt`" 2>&1"
    if ($LASTEXITCODE -ne 0) { throw "demo завершился с кодом $LASTEXITCODE" }
    "  -> 02-demo.txt"

    # --- 03: те же 12 проверок на уровне СУБД
    Reset-Db
    & sqlcmd @conn -i (Join-Path $root "db\04_checks.sql") -W -s "|" -f 65001 |
        Out-File -Encoding UTF8 (Join-Path $samples "03-sql-checks.txt")
    "  -> 03-sql-checks.txt"

    # --- 04: фильтры списка: все / свободные / выданные / списанные
    Reset-Db
    Run-Menu "04-equipment-filters.txt" "1`n`n`n1`n1`n`n1`n2`n`n1`n4`n`n0`n"

    # --- 05: успешная выдача CAM-003 и отказ при повторной выдаче той же единицы
    Reset-Db
    Run-Menu "05-rent-and-refusal.txt" "2`n3`n1`n7`nИванов П.С.`nСъёмка репортажа`n`n2`n3`n2`n3`nСидоров А.В.`n`n0`n"

    # --- 06: возврат просроченной единицы (3 дн. x 150 = 450) и проверка, что просрочек не осталось
    Reset-Db
    $mic = Q "SELECT r.Id FROM dbo.Rentals r JOIN dbo.Equipment e ON e.Id=r.EquipmentId WHERE r.ReturnedAt IS NULL AND e.InventoryNumber='MIC-001';"
    "     MIC-001 rental id = $mic"
    Run-Menu "06-return-penalty.txt" "4`n`n3`n$mic`n1`nИванов П.С.`n`n4`n`n0`n"

    # --- 07: выдача, возврат, история получателя, журнал действий
    Reset-Db
    $mic7 = Q "SELECT r.Id FROM dbo.Rentals r JOIN dbo.Equipment e ON e.Id=r.EquipmentId WHERE r.ReturnedAt IS NULL AND e.InventoryNumber='MIC-001';"
    "     MIC-001 rental id = $mic7"
    Run-Menu "07-history-audit.txt" "2`n3`n1`n10`nИванов П.С.`nКурсовая работа`n`n3`n$mic7`n1`nСмирнова О.И.`n`n5`n1`n`n6`n`n0`n"

    # --- 08: ошибки ввода: неверный пункт, не число, пустой ввод
    Reset-Db
    Run-Menu "08-input-errors.txt" "9`n`n2`nabc`n`n2`n`n`n0`n"

    # --- 09: попытка SQL-инъекции в комментарии к выдаче
    Reset-Db
    Run-Menu "09-sql-injection.txt" "2`n1`n1`n5`nИванов П.С.`n'; DROP TABLE dbo.Rentals; --`n`n0`n"
    $cnt = Q "SELECT COUNT(*) FROM dbo.Rentals;"
    $table = Q "SELECT CASE WHEN OBJECT_ID('dbo.Rentals','U') IS NULL THEN 'TABLE GONE' ELSE 'TABLE OK' END;"
    @(
        "",
        "=== ПРОВЕРКА СОСТОЯНИЯ БАЗЫ ПОСЛЕ ИНЪЕКЦИИ ===",
        "sqlcmd -Q `"SELECT COUNT(*) FROM dbo.Rentals; SELECT TOP 1 Comment FROM dbo.Rentals ORDER BY Id DESC;`"",
        "",
        "cnt",
        "---",
        $cnt,
        "",
        "Comment",
        "-------",
        "'; DROP TABLE dbo.Rentals; --",
        "",
        "Результат проверки существования таблицы: $table"
    ) | Out-File -Append -Encoding UTF8 (Join-Path $samples "09-sql-injection.txt")
    "  -> 09-sql-injection.txt (строк в Rentals: $cnt, таблица: $table)"

    # --- 10: имя оператора короче 3 символов
    Reset-Db
    Run-Menu "10-short-operator.txt" "2`n1`n1`n5`nИв`n`n0`n"

    # --- 11: неверный пароль в настройках
    cmd /c "dotnet run --no-build --project src\EquipmentRental -- --SqlServer:Password=WrongPass > `"$samples\11-connection-error.txt`" 2>&1"
    "  -> 11-connection-error.txt (код возврата $LASTEXITCODE, ожидается 2)"

    # --- вернуть демо-состояние, чтобы база осталась чистой
    Reset-Db
    "готово"
}
finally {
    Pop-Location
}
using Microsoft.Data.SqlClient;
using System.Data;

namespace EquipmentRental;

/// <summary>
/// Весь доступ к данным — через ADO.NET (SqlConnection / SqlCommand),
/// без ORM. Бизнес-логика выдачи и возврата вызывается из хранимых процедур.
/// </summary>
public sealed class RentalRepository
{
    private readonly string _connectionString;

    public RentalRepository(string connectionString) => _connectionString = connectionString;

    private SqlConnection CreateConnection() => new(_connectionString);

    /// <summary>Проверка подключения к БД при старте.</summary>
    public (string Server, string Database, string Product) GetServerInfo()
    {
        using var conn = CreateConnection();
        conn.Open();

        using var cmd = new SqlCommand("SELECT SUSER_SNAME(), DB_NAME(), CAST(SERVERPROPERTY('ProductVersion') AS NVARCHAR(50));", conn);
        using var reader = cmd.ExecuteReader();
        reader.Read();
        return (reader.GetString(0), reader.GetString(1), reader.GetString(2));
    }

    /// <summary>Список оборудования с необязательными фильтрами.</summary>
    public List<EquipmentRow> ListEquipment(string? status = null, int? categoryId = null)
    {
        var result = new List<EquipmentRow>();

        using var conn = CreateConnection();
        conn.Open();

        using var cmd = new SqlCommand("dbo.usp_ListEquipment", conn) { CommandType = CommandType.StoredProcedure };
        cmd.Parameters.Add("@Status", SqlDbType.NVarChar, 20).Value = (object?)status ?? DBNull.Value;
        cmd.Parameters.Add("@CategoryId", SqlDbType.Int).Value = (object?)categoryId ?? DBNull.Value;

        using var reader = cmd.ExecuteReader();
        while (reader.Read())
        {
            result.Add(new EquipmentRow(
                reader.GetInt32(0),
                reader.GetString(1),
                reader.GetString(2),
                reader.IsDBNull(3) ? null : reader.GetString(3),
                reader.GetString(4),
                reader.GetDecimal(5),
                reader.GetString(6),
                reader.IsDBNull(7) ? null : reader.GetString(7),
                reader.IsDBNull(8) ? null : reader.GetDateTime(8)));
        }

        return result;
    }

    public List<RecipientRow> ListRecipients()
    {
        var result = new List<RecipientRow>();

        using var conn = CreateConnection();
        conn.Open();

        using var cmd = new SqlCommand(
            "SELECT Id, FullName, StudentCardNumber, GroupName, Phone FROM dbo.Recipients WHERE IsActive = 1 ORDER BY FullName;",
            conn);

        using var reader = cmd.ExecuteReader();
        while (reader.Read())
        {
            result.Add(new RecipientRow(
                reader.GetInt32(0),
                reader.GetString(1),
                reader.GetString(2),
                reader.GetString(3),
                reader.IsDBNull(4) ? null : reader.GetString(4)));
        }

        return result;
    }

    /// <summary>Выдать оборудование. Возвращает номер выдачи.</summary>
    public int RentEquipment(int equipmentId, int recipientId, int days, string issuedBy, string? comment)
    {
        using var conn = CreateConnection();
        conn.Open();

        using var cmd = new SqlCommand("dbo.usp_RentEquipment", conn) { CommandType = CommandType.StoredProcedure };
        cmd.Parameters.Add("@EquipmentId", SqlDbType.Int).Value = equipmentId;
        cmd.Parameters.Add("@RecipientId", SqlDbType.Int).Value = recipientId;
        cmd.Parameters.Add("@Days", SqlDbType.Int).Value = days;
        cmd.Parameters.Add("@IssuedBy", SqlDbType.NVarChar, 80).Value = issuedBy;
        cmd.Parameters.Add("@Comment", SqlDbType.NVarChar, 400).Value = (object?)comment ?? DBNull.Value;

        var outId = cmd.Parameters.Add("@RentalId", SqlDbType.Int);
        outId.Direction = ParameterDirection.Output;

        using var reader = cmd.ExecuteReader();
        reader.Close();

        return outId.Value is int id ? id : 0;
    }

    /// <summary>Принять оборудование. Возвращает начисленную пеню.</summary>
    public decimal ReturnEquipment(int rentalId, string returnedTo, string condition, string? comment)
    {
        using var conn = CreateConnection();
        conn.Open();

        using var cmd = new SqlCommand("dbo.usp_ReturnEquipment", conn) { CommandType = CommandType.StoredProcedure };
        cmd.Parameters.Add("@RentalId", SqlDbType.Int).Value = rentalId;
        cmd.Parameters.Add("@ReturnedTo", SqlDbType.NVarChar, 80).Value = returnedTo;
        cmd.Parameters.Add("@Condition", SqlDbType.NVarChar, 20).Value = condition;
        cmd.Parameters.Add("@Comment", SqlDbType.NVarChar, 400).Value = (object?)comment ?? DBNull.Value;

        using var reader = cmd.ExecuteReader();
        if (reader.Read())
            return reader.GetDecimal(reader.GetOrdinal("Penalty"));

        return 0m;
    }

    public List<RentalRow> ListActiveRentals()
    {
        var result = new List<RentalRow>();

        using var conn = CreateConnection();
        conn.Open();

        using var cmd = new SqlCommand(
            "SELECT RentalId, InventoryNumber, EquipmentName, RecipientName, GroupName, IssuedAt, DueAt, OverdueDays, Penalty " +
            "FROM dbo.vw_ActiveRentals ORDER BY DueAt;", conn);

        using var reader = cmd.ExecuteReader();
        while (reader.Read())
        {
            result.Add(new RentalRow(
                reader.GetInt32(0),
                reader.GetString(1),
                reader.GetString(2),
                reader.GetString(3),
                reader.GetString(4),
                reader.GetDateTime(5),
                reader.GetDateTime(6),
                reader.GetInt32(7),
                reader.GetDecimal(8)));
        }

        return result;
    }

    public (int Count, decimal TotalPenalty) GetOverdueSummary()
    {
        using var conn = CreateConnection();
        conn.Open();

        using var cmd = new SqlCommand(
            "SELECT COUNT(*), ISNULL(SUM(Penalty), 0) FROM dbo.vw_OverdueRentals;", conn);

        using var reader = cmd.ExecuteReader();
        reader.Read();
        return (reader.GetInt32(0), reader.GetDecimal(1));
    }

    public List<HistoryRow> GetRecipientHistory(int recipientId)
    {
        var result = new List<HistoryRow>();

        using var conn = CreateConnection();
        conn.Open();

        using var cmd = new SqlCommand("dbo.usp_RecipientHistory", conn) { CommandType = CommandType.StoredProcedure };
        cmd.Parameters.Add("@RecipientId", SqlDbType.Int).Value = recipientId;

        using var reader = cmd.ExecuteReader();

        // Читаем по именам колонок процедуры, чтобы порядок в SELECT
        // можно было менять, не ломая разбор результата.
        var oRentalId   = reader.GetOrdinal("RentalId");
        var oName       = reader.GetOrdinal("EquipmentName");
        var oIssuedAt   = reader.GetOrdinal("IssuedAt");
        var oDueAt      = reader.GetOrdinal("DueAt");
        var oReturnedAt = reader.GetOrdinal("ReturnedAt");
        var oPenalty    = reader.GetOrdinal("Penalty");
        var oIssuedBy   = reader.GetOrdinal("IssuedBy");
        var oReturnedTo = reader.GetOrdinal("ReturnedTo");

        while (reader.Read())
        {
            result.Add(new HistoryRow(
                reader.GetInt32(oRentalId),
                reader.GetString(oName),
                reader.GetDateTime(oIssuedAt),
                reader.GetDateTime(oDueAt),
                reader.IsDBNull(oReturnedAt) ? null : reader.GetDateTime(oReturnedAt),
                reader.GetDecimal(oPenalty),
                reader.GetString(oIssuedBy),
                reader.IsDBNull(oReturnedTo) ? null : reader.GetString(oReturnedTo)));
        }

        return result;
    }

    /// <summary>Последние записи журнала действий.</summary>
    public List<(DateTime LoggedAt, string Action, string Details, string PerformedBy)> GetAuditTail(int take)
    {
        var result = new List<(DateTime, string, string, string)>();

        using var conn = CreateConnection();
        conn.Open();

        using var cmd = new SqlCommand(
            "SELECT TOP (@Take) LoggedAt, Action, Details, PerformedBy " +
            "FROM dbo.AuditLog ORDER BY Id DESC;", conn);
        cmd.Parameters.Add("@Take", SqlDbType.Int).Value = take;

        using var reader = cmd.ExecuteReader();
        while (reader.Read())
        {
            result.Add((
                reader.GetDateTime(0),
                reader.GetString(1),
                reader.IsDBNull(2) ? string.Empty : reader.GetString(2),
                reader.GetString(3)));
        }

        return result;
    }

    /// <summary>
    /// Прямая вставка выдачи в обход хранимой процедуры.
    /// Нужна для демонстрации: фильтрованный уникальный индекс
    /// должен отклонить вторую активную выдачу.
    /// </summary>
    public void InsertRawRental(int equipmentId, int recipientId)
    {
        using var conn = CreateConnection();
        conn.Open();

        using var cmd = new SqlCommand(
            "INSERT INTO dbo.Rentals (EquipmentId, RecipientId, DueAt, DailyRateAtIssue, IssuedBy) " +
            "VALUES (@EquipmentId, @RecipientId, DATEADD(DAY, 3, SYSDATETIME()), 1000.00, N'Обход процедуры');",
            conn);
        cmd.Parameters.Add("@EquipmentId", SqlDbType.Int).Value = equipmentId;
        cmd.Parameters.Add("@RecipientId", SqlDbType.Int).Value = recipientId;

        cmd.ExecuteNonQuery();
    }

    /// <summary>Сдвигает срок выдачи в прошлое — имитация просрочки для демонстрации.</summary>
    public void MakeOverdue(int rentalId, int days)
    {
        using var conn = CreateConnection();
        conn.Open();

        using var cmd = new SqlCommand(
            "UPDATE dbo.Rentals SET IssuedAt = DATEADD(DAY, -(@Days + 1), SYSDATETIME()), " +
            "DueAt = DATEADD(DAY, -@Days, SYSDATETIME()) WHERE Id = @RentalId;", conn);
        cmd.Parameters.Add("@Days", SqlDbType.Int).Value = days;
        cmd.Parameters.Add("@RentalId", SqlDbType.Int).Value = rentalId;

        cmd.ExecuteNonQuery();
    }

    /// <summary>
    /// Приводит операционные данные к демонстрационному состоянию:
    /// очищает выдачи и журнал, восстанавливает статусы оборудования,
    /// заново создаёт демонстрационные выдачи.
    /// </summary>
    public void ResetToDemo()
    {
        using var conn = CreateConnection();
        conn.Open();

        using var tx = conn.BeginTransaction();

        void Exec(string sql)
        {
            using var cmd = new SqlCommand(sql, conn, tx);
            cmd.ExecuteNonQuery();
        }

        Exec("DELETE FROM dbo.AuditLog;");
        Exec("DELETE FROM dbo.Rentals;");
        Exec("UPDATE dbo.Equipment SET Status = N'Available';");
        Exec("UPDATE dbo.Equipment SET Status = N'Retired'     WHERE InventoryNumber = N'CAM-009';");
        Exec("UPDATE dbo.Equipment SET Status = N'Maintenance' WHERE InventoryNumber = N'LEN-002';");

        /* Демонстрационные выдачи вставляются с явными Id (1..4), как в
           db\99_reset.sql. Иначе каждая самопроверка сдвигала бы счётчик
           вперёд, и обещанные в документации номера переставали бы совпадать. */
        Exec("SET IDENTITY_INSERT dbo.Rentals ON;");

        Exec("""
             INSERT INTO dbo.Rentals (Id, EquipmentId, RecipientId, IssuedAt, DueAt, DailyRateAtIssue, IssuedBy, Comment)
             VALUES (1, 2, 2, DATEADD(DAY, -2, SYSDATETIME()), DATEADD(DAY, 5, SYSDATETIME()), 1400.00, N'Иванов П.С.', N'Съёмка курсовой работы');
             """);

        Exec("""
             INSERT INTO dbo.Rentals (Id, EquipmentId, RecipientId, IssuedAt, DueAt, DailyRateAtIssue, IssuedBy, Comment)
             VALUES (2, 7, 1, DATEADD(DAY, -10, SYSDATETIME()), DATEADD(DAY, -3, SYSDATETIME()), 450.00, N'Иванов П.С.', N'Запись интервью');
             """);

        Exec("""
             INSERT INTO dbo.Rentals (Id, EquipmentId, RecipientId, IssuedAt, DueAt, ReturnedAt, DailyRateAtIssue, IssuedBy, ReturnedTo, Comment)
             VALUES (3, 11, 3, DATEADD(DAY, -14, SYSDATETIME()), DATEADD(DAY, -7, SYSDATETIME()),
                     DATEADD(DAY, -7, SYSDATETIME()), 300.00, N'Иванов П.С.', N'Смирнова О.И.', N'Возврат в срок');
             """);

        Exec("""
             INSERT INTO dbo.Rentals (Id, EquipmentId, RecipientId, IssuedAt, DueAt, ReturnedAt, DailyRateAtIssue, IssuedBy, ReturnedTo, Comment)
             VALUES (4, 10, 4, DATEADD(DAY, -12, SYSDATETIME()), DATEADD(DAY, -8, SYSDATETIME()),
                     DATEADD(DAY, -6, SYSDATETIME()), 500.00, N'Кузнецов А.П.', N'Смирнова О.И.', N'Студия задержала возврат');
             """);

        Exec("SET IDENTITY_INSERT dbo.Rentals OFF;");

        Exec("""
             INSERT INTO dbo.AuditLog (Action, EntityType, EntityId, Details, PerformedBy)
             VALUES (N'Reset', N'Database', NULL, N'Состояние приведено к демонстрационному', N'system');
             """);

        tx.Commit();

        /* Счётчик возвращается на 4: следующая настоящая выдача снова получает
           Id = 5. RESEED не откатывается транзакцией, поэтому он выполняется
           отдельно и уже после фиксации. */
        using (var reseed = new SqlCommand("DBCC CHECKIDENT (N'dbo.Rentals', RESEED, 4) WITH NO_INFOMSGS;", conn))
        {
            reseed.ExecuteNonQuery();
        }
    }
}
/*
  02_stored_procedures.sql
  Хранимые процедуры — вся бизнес-логика сосредоточена в БД.

    usp_RentEquipment    — выдать оборудование получателю
    usp_ReturnEquipment  — принять оборудование
    usp_ListEquipment    — список оборудования с фильтрами
    usp_OverdueReport    — отчёт по просрочкам
    usp_RecipientHistory — история получателя
    usp_EquipmentHistory — история единицы оборудования

  Все процедуры используют SET XACT_ABORT ON и TRY/CATCH,
  ошибки возвращаются через THROW с кодами 50001…50999.
*/

SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET ARITHABORT ON;
SET NUMERIC_ROUNDABORT OFF;
GO

/* ======================================================================
   usp_RentEquipment — выдача
   ====================================================================== */
CREATE OR ALTER PROCEDURE dbo.usp_RentEquipment
    @EquipmentId INT,
    @RecipientId INT,
    @Days        INT,
    @IssuedBy    NVARCHAR(80),
    @Comment     NVARCHAR(400) = NULL,
    @RentalId    INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @Days IS NULL OR @Days < 1 OR @Days > 90
        THROW 50001, N'Срок проката должен быть от 1 до 90 дней.', 1;

    IF @IssuedBy IS NULL OR LEN(LTRIM(RTRIM(@IssuedBy))) < 3
        THROW 50002, N'Не указано, кто выдаёт оборудование.', 1;

    IF NOT EXISTS (SELECT 1 FROM dbo.Recipients WHERE Id = @RecipientId AND IsActive = 1)
        THROW 50003, N'Получатель не найден или деактивирован.', 1;

    DECLARE @status NVARCHAR(20), @rate DECIMAL(10,2);

    SELECT @status = Status, @rate = DailyRate
      FROM dbo.Equipment
     WHERE Id = @EquipmentId;

    IF @status IS NULL
        THROW 50004, N'Оборудование не найдено.', 1;

    IF @status = N'Retired'
        THROW 50005, N'Списанное оборудование выдавать нельзя.', 1;

    IF @status = N'Maintenance'
        THROW 50006, N'Оборудование на обслуживании — выдача запрещена.', 1;

    IF EXISTS (SELECT 1 FROM dbo.Rentals WHERE EquipmentId = @EquipmentId AND ReturnedAt IS NULL)
        THROW 50007, N'Эта единица уже выдана и ещё не возвращена.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @now DATETIME2(0) = SYSDATETIME();

        INSERT INTO dbo.Rentals (EquipmentId, RecipientId, IssuedAt, DueAt,
                                 DailyRateAtIssue, IssuedBy, Comment)
        VALUES (@EquipmentId, @RecipientId, @now, DATEADD(DAY, @Days, @now),
                @rate, LTRIM(RTRIM(@IssuedBy)), @Comment);

        SET @RentalId = CAST(SCOPE_IDENTITY() AS INT);

        INSERT INTO dbo.AuditLog (Action, EntityType, EntityId, Details, PerformedBy)
        VALUES (N'Rent', N'Rental', @RentalId,
                CONCAT(N'Выдано оборудование #', @EquipmentId, N' получателю #', @RecipientId,
                       N' на ', @Days, N' дн. по ', @rate, N' руб./день'),
                LTRIM(RTRIM(@IssuedBy)));

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH

    SELECT @RentalId AS RentalId, N'OK' AS Result;
END
GO

/* ======================================================================
   usp_ReturnEquipment — возврат
   ====================================================================== */
CREATE OR ALTER PROCEDURE dbo.usp_ReturnEquipment
    @RentalId   INT,
    @ReturnedTo NVARCHAR(80),
    @Condition  NVARCHAR(20) = N'Available',  -- Available | Maintenance | Retired
    @Comment    NVARCHAR(400) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    IF @Condition NOT IN (N'Available', N'Maintenance', N'Retired')
        THROW 50101, N'Недопустимое состояние при возврате: допустимо Available, Maintenance, Retired.', 1;

    IF @ReturnedTo IS NULL OR LEN(LTRIM(RTRIM(@ReturnedTo))) < 3
        THROW 50102, N'Не указано, кто принимает оборудование.', 1;

    DECLARE @equipmentId INT, @returnedAt DATETIME2(0), @dueAt DATETIME2(0),
            @penaltyPerDay DECIMAL(10,2);

    SELECT @equipmentId   = EquipmentId,
           @returnedAt    = ReturnedAt,
           @dueAt         = DueAt,
           @penaltyPerDay = PenaltyPerDay
      FROM dbo.Rentals
     WHERE Id = @RentalId;

    IF @equipmentId IS NULL
        THROW 50103, N'Выдача с таким номером не найдена.', 1;

    IF @returnedAt IS NOT NULL
        THROW 50104, N'Эта выдача уже закрыта — повторный возврат невозможен.', 1;

    DECLARE @now DATETIME2(0) = SYSDATETIME();
    DECLARE @penalty DECIMAL(10,2) =
        CASE WHEN @now > @dueAt
             THEN DATEDIFF(DAY, @dueAt, @now) * @penaltyPerDay
             ELSE 0 END;

    BEGIN TRY
        BEGIN TRANSACTION;

        UPDATE dbo.Rentals
           SET ReturnedAt = @now,
               ReturnedTo = LTRIM(RTRIM(@ReturnedTo)),
               Comment    = COALESCE(@Comment, Comment)
         WHERE Id = @RentalId;

        /* Явно фиксируем новое состояние: Available / Maintenance / Retired. */
        UPDATE dbo.Equipment
           SET Status = @Condition
         WHERE Id = @equipmentId;

        INSERT INTO dbo.AuditLog (Action, EntityType, EntityId, Details, PerformedBy)
        VALUES (N'Return', N'Rental', @RentalId,
                CONCAT(N'Возврат оборудования #', @equipmentId,
                       N', состояние: ', @Condition,
                       N', пеня: ', @penalty, N' руб.'),
                LTRIM(RTRIM(@ReturnedTo)));

        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH

    SELECT @RentalId AS RentalId, @penalty AS Penalty, N'OK' AS Result;
END
GO

/* ======================================================================
   usp_ListEquipment — список оборудования
   ====================================================================== */
CREATE OR ALTER PROCEDURE dbo.usp_ListEquipment
    @Status     NVARCHAR(20) = NULL,   -- NULL = все
    @CategoryId INT          = NULL
AS
BEGIN
    SET NOCOUNT ON;

    SELECT e.Id,
           e.InventoryNumber,
           e.Name,
           e.Model,
           c.Name      AS CategoryName,
           e.DailyRate,
           e.Status,
           CASE WHEN r.Id IS NULL THEN NULL ELSE rc.FullName END AS CurrentHolder,
           r.DueAt     AS CurrentDueAt
      FROM dbo.Equipment  AS e
      JOIN dbo.Categories AS c ON c.Id = e.CategoryId
      LEFT JOIN dbo.Rentals    AS r  ON r.EquipmentId = e.Id AND r.ReturnedAt IS NULL
      LEFT JOIN dbo.Recipients AS rc ON rc.Id = r.RecipientId
     WHERE (@Status     IS NULL OR e.Status = @Status)
       AND (@CategoryId IS NULL OR e.CategoryId = @CategoryId)
     ORDER BY c.Name, e.InventoryNumber;
END
GO

/* ======================================================================
   usp_OverdueReport — отчёт по просрочкам
   ====================================================================== */
CREATE OR ALTER PROCEDURE dbo.usp_OverdueReport
AS
BEGIN
    SET NOCOUNT ON;

    SELECT RentalId,
           InventoryNumber,
           EquipmentName,
           RecipientName,
           GroupName,
           DueAt,
           OverdueDays,
           Penalty
      FROM dbo.vw_OverdueRentals
     ORDER BY OverdueDays DESC, InventoryNumber;

    SELECT COUNT(*)                     AS OverdueCount,
           ISNULL(SUM(Penalty), 0.00)   AS TotalPenalty
      FROM dbo.vw_OverdueRentals;
END
GO

/* ======================================================================
   usp_RecipientHistory — история получателя
   ====================================================================== */
CREATE OR ALTER PROCEDURE dbo.usp_RecipientHistory
    @RecipientId INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.Recipients WHERE Id = @RecipientId)
        THROW 50201, N'Получатель не найден.', 1;

    SELECT r.Id AS RentalId,
           e.InventoryNumber,
           e.Name AS EquipmentName,
           r.IssuedAt,
           r.DueAt,
           r.ReturnedAt,
           CAST(CASE WHEN r.ReturnedAt IS NULL AND SYSDATETIME() > r.DueAt
                     THEN DATEDIFF(DAY, r.DueAt, SYSDATETIME()) * r.PenaltyPerDay
                     WHEN r.ReturnedAt > r.DueAt
                     THEN DATEDIFF(DAY, r.DueAt, r.ReturnedAt) * r.PenaltyPerDay
                     ELSE 0 END AS DECIMAL(10,2)) AS Penalty,
           r.IssuedBy,
           r.ReturnedTo
      FROM dbo.Rentals  AS r
      JOIN dbo.Equipment AS e ON e.Id = r.EquipmentId
     WHERE r.RecipientId = @RecipientId
     ORDER BY r.IssuedAt DESC;
END
GO

/* ======================================================================
   usp_EquipmentHistory — история единицы оборудования
   ====================================================================== */
CREATE OR ALTER PROCEDURE dbo.usp_EquipmentHistory
    @EquipmentId INT
AS
BEGIN
    SET NOCOUNT ON;

    IF NOT EXISTS (SELECT 1 FROM dbo.Equipment WHERE Id = @EquipmentId)
        THROW 50202, N'Оборудование не найдено.', 1;

    SELECT r.Id AS RentalId,
           rc.FullName AS RecipientName,
           rc.GroupName,
           r.IssuedAt,
           r.DueAt,
           r.ReturnedAt,
           r.IssuedBy,
           r.ReturnedTo
      FROM dbo.Rentals    AS r
      JOIN dbo.Recipients AS rc ON rc.Id = r.RecipientId
     WHERE r.EquipmentId = @EquipmentId
     ORDER BY r.IssuedAt DESC;
END
GO

PRINT N'Хранимые процедуры созданы.';
GO
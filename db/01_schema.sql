/*
  ============================================================
  01_schema.sql — схема БД «Прокат оборудования»
  Вариант 02 (лаборатория выдаёт фотоаппараты/микрофоны)
  ============================================================

  Скрипт идемпотентен: существующие объекты удаляются и создаются заново.
  Выполняется в контексте базы EquipmentRental.

  Ключевое правило предметной области:
  у одной единицы оборудования не может быть двух активных выдач.
  Реализовано фильтрованным уникальным индексом
  UX_Rentals_OneActivePerEquipment (EquipmentId) WHERE ReturnedAt IS NULL.
*/

SET QUOTED_IDENTIFIER ON;
SET ANSI_NULLS ON;
SET ANSI_PADDING ON;
SET ANSI_WARNINGS ON;
SET CONCAT_NULL_YIELDS_NULL ON;
SET ARITHABORT ON;
SET NUMERIC_ROUNDABORT OFF;
GO

/* ---------- Удаление в порядке зависимостей ---------- */
IF OBJECT_ID(N'dbo.vw_OverdueRentals', N'V') IS NOT NULL DROP VIEW dbo.vw_OverdueRentals;
IF OBJECT_ID(N'dbo.vw_ActiveRentals',  N'V') IS NOT NULL DROP VIEW dbo.vw_ActiveRentals;
IF OBJECT_ID(N'dbo.trg_Rentals_SyncEquipmentStatus', N'TR') IS NOT NULL DROP TRIGGER dbo.trg_Rentals_SyncEquipmentStatus;
IF OBJECT_ID(N'dbo.AuditLog',  N'U') IS NOT NULL DROP TABLE dbo.AuditLog;
IF OBJECT_ID(N'dbo.Rentals',   N'U') IS NOT NULL DROP TABLE dbo.Rentals;
IF OBJECT_ID(N'dbo.Equipment', N'U') IS NOT NULL DROP TABLE dbo.Equipment;
IF OBJECT_ID(N'dbo.Recipients', N'U') IS NOT NULL DROP TABLE dbo.Recipients;
IF OBJECT_ID(N'dbo.Categories', N'U') IS NOT NULL DROP TABLE dbo.Categories;
GO

/* ---------- Справочник категорий ---------- */
CREATE TABLE dbo.Categories
(
    Id   INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Categories PRIMARY KEY,
    Name NVARCHAR(60) NOT NULL CONSTRAINT UQ_Categories_Name UNIQUE
);
GO

/* ---------- Оборудование ---------- */
CREATE TABLE dbo.Equipment
(
    Id              INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Equipment PRIMARY KEY,
    InventoryNumber NVARCHAR(20)  NOT NULL CONSTRAINT UQ_Equipment_InventoryNumber UNIQUE,
    Name            NVARCHAR(120) NOT NULL,
    Model           NVARCHAR(80)  NULL,
    CategoryId      INT           NOT NULL CONSTRAINT FK_Equipment_Categories REFERENCES dbo.Categories (Id),
    SerialNumber    NVARCHAR(60)  NULL,
    DailyRate       DECIMAL(10,2) NOT NULL,
    Status          NVARCHAR(20)  NOT NULL CONSTRAINT DF_Equipment_Status DEFAULT N'Available',
    PurchasedOn     DATE          NULL,

    CONSTRAINT CK_Equipment_DailyRate CHECK (DailyRate >= 0),
    CONSTRAINT CK_Equipment_Status CHECK (Status IN (N'Available', N'InUse', N'Maintenance', N'Retired')),
    CONSTRAINT CK_Equipment_Name CHECK (LEN(LTRIM(RTRIM(Name))) >= 3)
);
GO

/* Серийный номер уникален, но может отсутствовать у нескольких единиц. */
CREATE UNIQUE INDEX UX_Equipment_SerialNumber
    ON dbo.Equipment (SerialNumber)
    WHERE SerialNumber IS NOT NULL;
GO

CREATE INDEX IX_Equipment_Status_Category
    ON dbo.Equipment (Status, CategoryId)
    INCLUDE (InventoryNumber, Name, DailyRate);
GO

/* ---------- Получатели ---------- */
CREATE TABLE dbo.Recipients
(
    Id                INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Recipients PRIMARY KEY,
    FullName          NVARCHAR(120) NOT NULL,
    StudentCardNumber NVARCHAR(20)  NOT NULL CONSTRAINT UQ_Recipients_Card UNIQUE,
    GroupName         NVARCHAR(20)  NOT NULL,
    Phone             NVARCHAR(30)  NULL,
    IsActive          BIT           NOT NULL CONSTRAINT DF_Recipients_IsActive DEFAULT (1),

    CONSTRAINT CK_Recipients_FullName CHECK (LEN(LTRIM(RTRIM(FullName))) >= 5)
);
GO

/* ---------- Выдачи ---------- */
CREATE TABLE dbo.Rentals
(
    Id                INT IDENTITY(1,1) NOT NULL CONSTRAINT PK_Rentals PRIMARY KEY,
    EquipmentId       INT           NOT NULL CONSTRAINT FK_Rentals_Equipment REFERENCES dbo.Equipment (Id),
    RecipientId       INT           NOT NULL CONSTRAINT FK_Rentals_Recipients REFERENCES dbo.Recipients (Id),
    IssuedAt          DATETIME2(0)  NOT NULL CONSTRAINT DF_Rentals_IssuedAt DEFAULT SYSDATETIME(),
    DueAt             DATETIME2(0)  NOT NULL,
    ReturnedAt        DATETIME2(0)  NULL,
    DailyRateAtIssue  DECIMAL(10,2) NOT NULL,
    PenaltyPerDay     DECIMAL(10,2) NOT NULL CONSTRAINT DF_Rentals_PenaltyPerDay DEFAULT (150.00),
    IssuedBy          NVARCHAR(80)  NOT NULL,
    ReturnedTo        NVARCHAR(80)  NULL,
    Comment           NVARCHAR(400) NULL,

    CONSTRAINT CK_Rentals_DailyRate CHECK (DailyRateAtIssue >= 0),
    CONSTRAINT CK_Rentals_PenaltyPerDay CHECK (PenaltyPerDay >= 0),
    CONSTRAINT CK_Rentals_DueAfterIssue CHECK (DueAt > IssuedAt),
    CONSTRAINT CK_Rentals_ReturnedAfterIssue CHECK (ReturnedAt IS NULL OR ReturnedAt >= IssuedAt)
);
GO

/* ГЛАВНОЕ ПРАВИЛО: одна активная выдача на единицу оборудования. */
CREATE UNIQUE INDEX UX_Rentals_OneActivePerEquipment
    ON dbo.Rentals (EquipmentId)
    WHERE ReturnedAt IS NULL;
GO

CREATE INDEX IX_Rentals_Recipient
    ON dbo.Rentals (RecipientId, IssuedAt DESC);
GO

CREATE INDEX IX_Rentals_ActiveOverdue
    ON dbo.Rentals (DueAt)
    WHERE ReturnedAt IS NULL;
GO

/* ---------- Журнал действий ---------- */
CREATE TABLE dbo.AuditLog
(
    Id          BIGINT IDENTITY(1,1) NOT NULL CONSTRAINT PK_AuditLog PRIMARY KEY,
    LoggedAt    DATETIME2(3) NOT NULL CONSTRAINT DF_AuditLog_LoggedAt DEFAULT SYSDATETIME(),
    Action      NVARCHAR(40)  NOT NULL,
    EntityType  NVARCHAR(40)  NOT NULL,
    EntityId    INT           NULL,
    Details     NVARCHAR(600) NULL,
    PerformedBy NVARCHAR(80)  NOT NULL
);
GO

CREATE INDEX IX_AuditLog_LoggedAt ON dbo.AuditLog (LoggedAt DESC);
GO

/* ---------- Триггер: статус оборудования следует за выдачами ---------- */
CREATE TRIGGER dbo.trg_Rentals_SyncEquipmentStatus
ON dbo.Rentals
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    ;WITH Affected AS
    (
        SELECT EquipmentId FROM inserted
        UNION
        SELECT EquipmentId FROM deleted
    )
    UPDATE e
       SET e.Status = CASE
                          WHEN EXISTS (SELECT 1 FROM dbo.Rentals AS r
                                        WHERE r.EquipmentId = e.Id AND r.ReturnedAt IS NULL)
                          THEN N'InUse'
                          ELSE N'Available'
                      END
      FROM dbo.Equipment AS e
      JOIN Affected     AS a ON a.EquipmentId = e.Id
     WHERE e.Status IN (N'Available', N'InUse');  -- Maintenance и Retired не трогаем
END
GO

/* ---------- Активные выдачи с расчётом просрочки ---------- */
CREATE VIEW dbo.vw_ActiveRentals
AS
SELECT r.Id                                     AS RentalId,
       e.Id                                     AS EquipmentId,
       e.InventoryNumber,
       e.Name                                   AS EquipmentName,
       e.Model,
       c.Name                                   AS CategoryName,
       rc.Id                                    AS RecipientId,
       rc.FullName                              AS RecipientName,
       rc.GroupName,
       rc.StudentCardNumber,
       r.IssuedAt,
       r.DueAt,
       r.DailyRateAtIssue,
       r.IssuedBy,
       CASE WHEN SYSDATETIME() > r.DueAt
            THEN DATEDIFF(DAY, r.DueAt, SYSDATETIME())
            ELSE 0 END                          AS OverdueDays,
       CAST(CASE WHEN SYSDATETIME() > r.DueAt
                 THEN DATEDIFF(DAY, r.DueAt, SYSDATETIME()) * r.PenaltyPerDay
                 ELSE 0 END AS DECIMAL(10,2))   AS Penalty
  FROM dbo.Rentals    AS r
  JOIN dbo.Equipment  AS e  ON e.Id  = r.EquipmentId
  JOIN dbo.Categories AS c  ON c.Id  = e.CategoryId
  JOIN dbo.Recipients AS rc ON rc.Id = r.RecipientId
 WHERE r.ReturnedAt IS NULL;
GO

/* ---------- Просрочки ---------- */
CREATE VIEW dbo.vw_OverdueRentals
AS
SELECT *
  FROM dbo.vw_ActiveRentals
 WHERE OverdueDays > 0;
GO

PRINT N'Схема создана: Categories, Equipment, Recipients, Rentals, AuditLog, представления, триггер.';
GO
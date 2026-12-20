/*
  ============================================================
  99_reset.sql — сброс операционных данных
  ============================================================
  Удаляет все выдачи и журнал, восстанавливает статусы
  оборудования согласно 03_seed.sql и заново загружает
  демонстрационные выдачи.

  Полезно, если нужно вернуть базу в исходное состояние
  демонстрации, не пересоздавая схему.
*/

SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
GO

DELETE FROM dbo.AuditLog;
DELETE FROM dbo.Rentals;

UPDATE dbo.Equipment SET Status = N'Available';
UPDATE dbo.Equipment SET Status = N'Retired'     WHERE InventoryNumber = N'CAM-009';
UPDATE dbo.Equipment SET Status = N'Maintenance' WHERE InventoryNumber = N'LEN-002';
GO

/*
  Демонстрационные выдачи вставляются с явными Id (1..4), а счётчик
  затем сбрасывается на 4. Благодаря этому номера выдач воспроизводимы:
  первая настоящая выдача после сброса всегда получает Id = 5.
  Поэтому номера в документации и образцах совпадают от прогона к прогону.
*/
SET IDENTITY_INSERT dbo.Rentals ON;

INSERT INTO dbo.Rentals (Id, EquipmentId, RecipientId, IssuedAt, DueAt, DailyRateAtIssue, IssuedBy, Comment)
VALUES (1, 2, 2, DATEADD(DAY, -2, SYSDATETIME()), DATEADD(DAY, 5, SYSDATETIME()),
        1400.00, N'Иванов П.С.', N'Съёмка курсовой работы');

INSERT INTO dbo.Rentals (Id, EquipmentId, RecipientId, IssuedAt, DueAt, DailyRateAtIssue, IssuedBy, Comment)
VALUES (2, 7, 1, DATEADD(DAY, -10, SYSDATETIME()), DATEADD(DAY, -3, SYSDATETIME()), 450.00, N'Иванов П.С.', N'Запись интервью');

INSERT INTO dbo.Rentals (Id, EquipmentId, RecipientId, IssuedAt, DueAt, ReturnedAt, DailyRateAtIssue, IssuedBy, ReturnedTo, Comment)
VALUES (3, 11, 3, DATEADD(DAY, -14, SYSDATETIME()), DATEADD(DAY, -7, SYSDATETIME()),
        DATEADD(DAY, -7, SYSDATETIME()), 300.00, N'Иванов П.С.', N'Смирнова О.И.', N'Возврат в срок');

INSERT INTO dbo.Rentals (Id, EquipmentId, RecipientId, IssuedAt, DueAt, ReturnedAt, DailyRateAtIssue, IssuedBy, ReturnedTo, Comment)
VALUES (4, 10, 4, DATEADD(DAY, -12, SYSDATETIME()), DATEADD(DAY, -8, SYSDATETIME()),
        DATEADD(DAY, -6, SYSDATETIME()), 500.00, N'Кузнецов А.П.', N'Смирнова О.И.', N'Студия задержала возврат');

SET IDENTITY_INSERT dbo.Rentals OFF;
GO

/* Счётчик на 4: следующая выдача получит Id = 5. */
DBCC CHECKIDENT (N'dbo.Rentals', RESEED, 4) WITH NO_INFOMSGS;
GO

INSERT INTO dbo.AuditLog (Action, EntityType, EntityId, Details, PerformedBy)
VALUES (N'Reset', N'Database', NULL, N'Операционные данные сброшены к демонстрационному состоянию', N'system');
GO

PRINT N'Операционные данные сброшены, демонстрационные выдачи восстановлены.';
GO
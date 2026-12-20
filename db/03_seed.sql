/*
  ============================================================
  03_seed.sql - демонстрационные данные (все данные вымышлены)
  ============================================================
  Скрипт идемпотентен: сначала очищает таблицы, затем вставляет
  записи с ЯВНЫМИ значениями Id (IDENTITY_INSERT).

  Явные Id нужны, чтобы приёмочные проверки 04_checks.sql могли
  ссылаться на конкретное оборудование и получателей, а также
  чтобы результат не зависел от состояния счётчиков IDENTITY
  (DBCC CHECKIDENT ... RESEED, 0 на пустой таблице, как известно,
  отдаёт первый Id = 0 и ломает внешние ключи).

  Эталонное соответствие Id:
    Оборудование
      1  CAM-001  Canon EOS R6              Available    (свободно)
      2  CAM-002  Nikon Z6 II               InUse        (демо-выдача)
      3  CAM-003  Sony A7 III               Available
      4  CAM-009  Canon EOS 5D Mark IV      Retired      (списано)
      5  LEN-001  RF 24-70mm f/2.8L         Available
      6  LEN-002  EF 70-200mm f/2.8L        Maintenance  (обслуживание)
      7  MIC-001  Rode Wireless GO II       InUse        (демо-выдача, просрочка)
      8  MIC-002  Shure MV7                 Available
      9  LGT-001  Aputure 120D II           Available
     10  LGT-002  Godox SL60W               Available    (демо-выдача, закрыта)
     11  STD-001  Manfrotto MT055           Available    (демо-выдача, закрыта)
     12  STD-002  Benro A2573FS4            Available

    Получатели
      1  Петров Алексей Николаевич    ИС-21-1
      2  Соколова Мария Андреевна     ИС-21-1
      3  Морозов Денис Викторович     ИС-21-2
      4  Волкова Анна Сергеевна       ИС-21-2
      5  Захаров Илья Андреевич       ИС-22-1
*/

SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;
GO

/* ---------- Очистка в порядке зависимостей ---------- */
DELETE FROM dbo.AuditLog;
DELETE FROM dbo.Rentals;
DELETE FROM dbo.Equipment;
DELETE FROM dbo.Recipients;
DELETE FROM dbo.Categories;
GO

/* ---------- Категории ---------- */
SET IDENTITY_INSERT dbo.Categories ON;
INSERT INTO dbo.Categories (Id, Name) VALUES
    (1, N'Фотоаппараты'),
    (2, N'Объективы'),
    (3, N'Микрофоны'),
    (4, N'Свет'),
    (5, N'Штативы');
SET IDENTITY_INSERT dbo.Categories OFF;
GO

/* ---------- Оборудование ----------
   Status задаётся как в реальной жизни:
   Retired и Maintenance принадлежат самим единицам, а Available/InUse
   выставляет триггер по фактическим выдачам ниже.
*/
SET IDENTITY_INSERT dbo.Equipment ON;
INSERT INTO dbo.Equipment (Id, InventoryNumber, Name, Model, CategoryId, SerialNumber, DailyRate, Status, PurchasedOn) VALUES
    ( 1, N'CAM-001', N'Фотоаппарат Canon EOS R6',           N'Canon EOS R6',         1, N'SN-CAM-0001', 1500.00, N'Available',   '2024-03-12'),
    ( 2, N'CAM-002', N'Фотоаппарат Nikon Z6 II',            N'Nikon Z6 II',          1, N'SN-CAM-0002', 1400.00, N'Available',   '2024-05-02'),
    ( 3, N'CAM-003', N'Фотоаппарат Sony A7 III',            N'Sony A7 III',          1, N'SN-CAM-0003', 1300.00, N'Available',   '2025-01-20'),
    ( 4, N'CAM-009', N'Фотоаппарат Canon EOS 5D Mark IV',   N'Canon EOS 5D Mark IV', 1, N'SN-CAM-0009', 1100.00, N'Retired',     '2018-06-10'),
    ( 5, N'LEN-001', N'Объектив RF 24-70mm f/2.8L',         N'Canon RF 24-70',       2, N'SN-LEN-0001', 1200.00, N'Available',   '2024-03-12'),
    ( 6, N'LEN-002', N'Объектив EF 70-200mm f/2.8L IS III', N'Canon EF 70-200',      2, N'SN-LEN-0002', 1600.00, N'Maintenance', '2024-03-12'),
    ( 7, N'MIC-001', N'Микрофон Rode Wireless GO II',       N'Rode Wireless GO II',  3, N'SN-MIC-0001',  450.00, N'Available',   '2025-02-11'),
    ( 8, N'MIC-002', N'Микрофон Shure MV7',                 N'Shure MV7',            3, N'SN-MIC-0002',  350.00, N'Available',   '2025-02-11'),
    ( 9, N'LGT-001', N'Свет Aputure 120D II + софтбокс',    N'Aputure 120D II',      4, N'SN-LGT-0001',  900.00, N'Available',   '2024-09-15'),
    (10, N'LGT-002', N'Свет Godox SL60W',                   N'Godox SL60W',          4, N'SN-LGT-0002',  500.00, N'Available',   '2024-09-15'),
    (11, N'STD-001', N'Штатив Manfrotto MT055',             N'Manfrotto MT055',      5, N'SN-STD-0001',  300.00, N'Available',   '2024-10-01'),
    (12, N'STD-002', N'Штатив Benro A2573FS4',              N'Benro A2573FS4',       5, N'SN-STD-0002',  250.00, N'Available',   '2024-10-01');
SET IDENTITY_INSERT dbo.Equipment OFF;
GO

/* ---------- Получатели ---------- */
SET IDENTITY_INSERT dbo.Recipients ON;
INSERT INTO dbo.Recipients (Id, FullName, StudentCardNumber, GroupName, Phone) VALUES
    (1, N'Петров Алексей Николаевич', N'СК-24001', N'ИС-21-1', N'+7-901-200-20-01'),
    (2, N'Соколова Мария Андреевна',  N'СК-24002', N'ИС-21-1', N'+7-901-200-20-02'),
    (3, N'Морозов Денис Викторович',  N'СК-24003', N'ИС-21-2', N'+7-901-200-20-03'),
    (4, N'Волкова Анна Сергеевна',    N'СК-24004', N'ИС-21-2', N'+7-901-200-20-04'),
    (5, N'Захаров Илья Андреевич',    N'СК-24005', N'ИС-22-1', N'+7-901-200-20-05');
SET IDENTITY_INSERT dbo.Recipients OFF;
GO

/* ---------- Демонстрационные выдачи ----------
   1) активная, возврат через 5 дней      — CAM-002 у Соколовой;
   2) активная, просрочка на 3 дня        — MIC-001 у Петрова;
   3) закрытая в срок                     — STD-001 у Морозова;
   4) закрытая с просрочкой на 2 дня      — LGT-002 у Волковой.
   Триггер trg_Rentals_SyncEquipmentStatus сам переведёт
   CAM-002 и MIC-001 в статус InUse.
   Id заданы явно (1..4), чтобы номера выдач были воспроизводимы.
*/
SET IDENTITY_INSERT dbo.Rentals ON;

INSERT INTO dbo.Rentals (Id, EquipmentId, RecipientId, IssuedAt, DueAt, DailyRateAtIssue, IssuedBy, Comment)
VALUES (1, 2, 2, DATEADD(DAY, -2, SYSDATETIME()), DATEADD(DAY, 5, SYSDATETIME()),
        1400.00, N'Иванов П.С.', N'Съёмка курсовой работы');

INSERT INTO dbo.Rentals (Id, EquipmentId, RecipientId, IssuedAt, DueAt, DailyRateAtIssue, IssuedBy, Comment)
VALUES (2, 7, 1, DATEADD(DAY, -10, SYSDATETIME()), DATEADD(DAY, -3, SYSDATETIME()),
        450.00, N'Иванов П.С.', N'Запись интервью');

INSERT INTO dbo.Rentals (Id, EquipmentId, RecipientId, IssuedAt, DueAt, ReturnedAt, DailyRateAtIssue, IssuedBy, ReturnedTo, Comment)
VALUES (3, 11, 3, DATEADD(DAY, -14, SYSDATETIME()), DATEADD(DAY, -7, SYSDATETIME()),
        DATEADD(DAY, -7, SYSDATETIME()), 300.00, N'Иванов П.С.', N'Смирнова О.И.', N'Возврат в срок');

INSERT INTO dbo.Rentals (Id, EquipmentId, RecipientId, IssuedAt, DueAt, ReturnedAt, DailyRateAtIssue, IssuedBy, ReturnedTo, Comment)
VALUES (4, 10, 4, DATEADD(DAY, -12, SYSDATETIME()), DATEADD(DAY, -8, SYSDATETIME()),
        DATEADD(DAY, -6, SYSDATETIME()), 500.00, N'Кузнецов А.П.', N'Смирнова О.И.', N'Студия задержала возврат');

SET IDENTITY_INSERT dbo.Rentals OFF;
GO

/* Счётчик на 4: первая настоящая выдача получит Id = 5 в любом прогоне. */
DBCC CHECKIDENT (N'dbo.Rentals', RESEED, 4) WITH NO_INFOMSGS;
GO

INSERT INTO dbo.AuditLog (Action, EntityType, EntityId, Details, PerformedBy)
VALUES (N'Seed', N'Database', NULL, N'Загружены демонстрационные данные', N'system');
GO

PRINT N'Демо-данные загружены: 5 категорий, 12 единиц оборудования, 5 получателей, 4 выдачи.';
GO
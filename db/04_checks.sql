/*
  ============================================================
  04_checks.sql — ПРИЁМОЧНЫЙ ПРОТОКОЛ (12 проверок)
  ============================================================
  В задании требуется не менее 6 проверок с входными данными,
  ожидаемым и фактическим результатом. Здесь их 12.

  Скрипт ПОВТОРЯЕМ: в начале он приводит операционные данные
  (выдачи и журнал) к демонстрационному состоянию, поэтому его
  можно запускать сколько угодно раз подряд, не пересоздавая БД.

  Запуск:
    sqlcmd -S .\SQLEXPRESS -U sa -P *** -C -I -d EquipmentRental -i db\04_checks.sql

  Эталонные Id (из 03_seed.sql):
    Оборудование:
      1  CAM-001  Canon EOS R6            свободно
      2  CAM-002  Nikon Z6 II             выдано (демо-выдача, в срок)
      3  CAM-003  Sony A7 III             свободно
      4  CAM-009  Canon EOS 5D Mark IV    СПИСАНО (Retired)
      5  LEN-001  RF 24-70mm              свободно
      6  LEN-002  EF 70-200mm             НА ОБСЛУЖИВАНИИ (Maintenance)
      7  MIC-001  Rode Wireless GO II     выдано, просрочка 3 дня
      8  MIC-002  Shure MV7               свободно
      9  LGT-001  Aputure 120D II         свободно
     10  LGT-002  Godox SL60W             свободно
     11  STD-001  Manfrotto MT055         свободно
     12  STD-002  Benro A2573FS4          свободно
    Получатели:
      1 Петров  2 Соколова  3 Морозов  4 Волкова  5 Захаров
*/

SET NOCOUNT ON;
SET QUOTED_IDENTIFIER ON;
SET XACT_ABORT ON;

/* ============================================================
   ПРИВЕДЕНИЕ К ДЕМОНСТРАЦИОННОМУ СОСТОЯНИЮ (как в 03_seed.sql)
   ============================================================ */
DELETE FROM dbo.AuditLog;
DELETE FROM dbo.Rentals;

/* Статусы единиц, которые задаются вручную (не триггером). */
UPDATE dbo.Equipment SET Status = N'Available';
UPDATE dbo.Equipment SET Status = N'Retired'     WHERE Id = 4;   -- CAM-009
UPDATE dbo.Equipment SET Status = N'Maintenance' WHERE Id = 6;   -- LEN-002

/* Четыре демонстрационные выдачи: две активные, две закрытые.
   Id заданы явно (1..4), счётчик затем сбрасывается на 4 — так номера
   выдач в выводе проверок воспроизводимы при повторных прогонах. */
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

DBCC CHECKIDENT (N'dbo.Rentals', RESEED, 4) WITH NO_INFOMSGS;

INSERT INTO dbo.AuditLog (Action, EntityType, EntityId, Details, PerformedBy)
VALUES (N'Reset', N'Database', NULL, N'Состояние приведено к демонстрационному для приёмочных проверок', N'system');

/* ============================================================
   ТАБЛИЦА РЕЗУЛЬТАТОВ
   ============================================================ */
IF OBJECT_ID(N'tempdb..#Results') IS NOT NULL DROP TABLE #Results;

CREATE TABLE #Results
(
    CheckNo  INT           NOT NULL,
    Title    NVARCHAR(200) NOT NULL,
    Expected NVARCHAR(200) NOT NULL,
    Actual   NVARCHAR(300) NOT NULL,
    Verdict  NVARCHAR(10)  NOT NULL
);

DECLARE @act NVARCHAR(300), @rentalId INT, @rid INT;

/* ============ 1. Выдача свободного оборудования ============ */
SET @rentalId = NULL;
BEGIN TRY
    EXEC dbo.usp_RentEquipment
         @EquipmentId = 1, @RecipientId = 3, @Days = 5,
         @IssuedBy = N'Иванов П.С.', @Comment = N'Приёмочная проверка',
         @RentalId = @rentalId OUTPUT;
    SET @act = CONCAT(N'создана выдача №', @rentalId);
END TRY
BEGIN CATCH
    SET @act = CONCAT(N'ошибка: ', ERROR_MESSAGE());
END CATCH

INSERT INTO #Results VALUES (1, N'Выдача свободного оборудования',
    N'выдача создана', @act,
    CASE WHEN ISNULL(@rentalId, 0) > 0 THEN N'PASS' ELSE N'FAIL' END);

/* ============ 2. Статус оборудования становится InUse ============ */
SELECT @act = Status FROM dbo.Equipment WHERE Id = 1;
INSERT INTO #Results VALUES (2, N'После выдачи статус единицы = InUse',
    N'InUse', ISNULL(@act, N'<нет>'),
    CASE WHEN @act = N'InUse' THEN N'PASS' ELSE N'FAIL' END);

/* ============ 3. Повторная выдача занятой единицы ============ */
BEGIN TRY
    EXEC dbo.usp_RentEquipment @EquipmentId = 1, @RecipientId = 2, @Days = 3,
         @IssuedBy = N'Смирнова О.И.', @RentalId = @rid OUTPUT;
    SET @act = N'выдача разрешена (ОШИБКА)';
END TRY
BEGIN CATCH
    SET @act = CONCAT(N'отклонено: ', ERROR_MESSAGE());
END CATCH
INSERT INTO #Results VALUES (3, N'Повторная выдача занятой единицы запрещена',
    N'отклонено', @act,
    CASE WHEN @act LIKE N'отклонено%' THEN N'PASS' ELSE N'FAIL' END);

/* ============ 4. Обход процедуры: прямой INSERT второй активной выдачи ============ */
BEGIN TRY
    INSERT INTO dbo.Rentals (EquipmentId, RecipientId, DueAt, DailyRateAtIssue, IssuedBy)
    VALUES (1, 2, DATEADD(DAY, 3, SYSDATETIME()), 1500.00, N'Обход процедуры');
    SET @act = N'вставка прошла (ОШИБКА)';
END TRY
BEGIN CATCH
    SET @act = CONCAT(N'заблокировано: ', ERROR_MESSAGE());
END CATCH
INSERT INTO #Results VALUES (4, N'Уникальный индекс не даёт две активные выдачи',
    N'заблокировано', @act,
    CASE WHEN @act LIKE N'заблокировано%' THEN N'PASS' ELSE N'FAIL' END);

/* ============ 5. Выдача списанного оборудования (CAM-009, Id 4) ============ */
BEGIN TRY
    EXEC dbo.usp_RentEquipment @EquipmentId = 4, @RecipientId = 1, @Days = 3,
         @IssuedBy = N'Иванов П.С.', @RentalId = @rid OUTPUT;
    SET @act = N'выдача разрешена (ОШИБКА)';
END TRY
BEGIN CATCH
    SET @act = CONCAT(N'отклонено: ', ERROR_MESSAGE());
END CATCH
INSERT INTO #Results VALUES (5, N'Списанное оборудование не выдаётся',
    N'отклонено', @act,
    CASE WHEN @act LIKE N'отклонено%' THEN N'PASS' ELSE N'FAIL' END);

/* ============ 6. Выдача оборудования на обслуживании (LEN-002, Id 6) ============ */
BEGIN TRY
    EXEC dbo.usp_RentEquipment @EquipmentId = 6, @RecipientId = 1, @Days = 3,
         @IssuedBy = N'Иванов П.С.', @RentalId = @rid OUTPUT;
    SET @act = N'выдача разрешена (ОШИБКА)';
END TRY
BEGIN CATCH
    SET @act = CONCAT(N'отклонено: ', ERROR_MESSAGE());
END CATCH
INSERT INTO #Results VALUES (6, N'Оборудование на обслуживании не выдаётся',
    N'отклонено', @act,
    CASE WHEN @act LIKE N'отклонено%' THEN N'PASS' ELSE N'FAIL' END);

/* ============ 7. Некорректный срок проката (граничный случай) ============ */
BEGIN TRY
    EXEC dbo.usp_RentEquipment @EquipmentId = 12, @RecipientId = 1, @Days = 0,
         @IssuedBy = N'Иванов П.С.', @RentalId = @rid OUTPUT;
    SET @act = N'выдача разрешена (ОШИБКА)';
END TRY
BEGIN CATCH
    SET @act = CONCAT(N'отклонено: ', ERROR_MESSAGE());
END CATCH
INSERT INTO #Results VALUES (7, N'Срок проката 0 дней отклоняется',
    N'отклонено', @act,
    CASE WHEN @act LIKE N'отклонено%' THEN N'PASS' ELSE N'FAIL' END);

/* ============ 8. Несуществующий получатель ============ */
BEGIN TRY
    EXEC dbo.usp_RentEquipment @EquipmentId = 12, @RecipientId = 99999, @Days = 3,
         @IssuedBy = N'Иванов П.С.', @RentalId = @rid OUTPUT;
    SET @act = N'выдача разрешена (ОШИБКА)';
END TRY
BEGIN CATCH
    SET @act = CONCAT(N'отклонено: ', ERROR_MESSAGE());
END CATCH
INSERT INTO #Results VALUES (8, N'Несуществующий получатель отклоняется',
    N'отклонено', @act,
    CASE WHEN @act LIKE N'отклонено%' THEN N'PASS' ELSE N'FAIL' END);

/* ============ 9. Возврат в срок освобождает оборудование ============ */
DECLARE @freeStatus NVARCHAR(20);

BEGIN TRY
    EXEC dbo.usp_ReturnEquipment @RentalId = @rentalId, @ReturnedTo = N'Иванов П.С.',
         @Condition = N'Available', @Comment = N'Возврат в срок';
    SET @act = N'возврат выполнен';
END TRY
BEGIN CATCH
    SET @act = CONCAT(N'ошибка: ', ERROR_MESSAGE());
END CATCH

SELECT @freeStatus = Status FROM dbo.Equipment WHERE Id = 1;
INSERT INTO #Results VALUES (9, N'Возврат в срок освобождает оборудование',
    N'Available', ISNULL(@freeStatus, N'<нет>'),
    CASE WHEN @freeStatus = N'Available' THEN N'PASS' ELSE N'FAIL' END);

/* ============ 10. Повторный возврат той же выдачи ============ */
BEGIN TRY
    EXEC dbo.usp_ReturnEquipment @RentalId = @rentalId, @ReturnedTo = N'Иванов П.С.',
         @Condition = N'Available';
    SET @act = N'возврат разрешён (ОШИБКА)';
END TRY
BEGIN CATCH
    SET @act = CONCAT(N'отклонено: ', ERROR_MESSAGE());
END CATCH
INSERT INTO #Results VALUES (10, N'Повторный возврат запрещён',
    N'отклонено', @act,
    CASE WHEN @act LIKE N'отклонено%' THEN N'PASS' ELSE N'FAIL' END);

/* ============ 11. Просрочка рассчитывает пеню ============ */
DECLARE @dueRental INT = NULL;

EXEC dbo.usp_RentEquipment @EquipmentId = 3, @RecipientId = 5, @Days = 1,
     @IssuedBy = N'Смирнова О.И.', @RentalId = @dueRental OUTPUT;

/* Имитируем просрочку: срок истёк 4 дня назад.
   Пеня = 4 дня × 150 ₽/день = 600 ₽. */
UPDATE dbo.Rentals
   SET IssuedAt = DATEADD(DAY, -5, SYSDATETIME()),
       DueAt    = DATEADD(DAY, -4, SYSDATETIME())
 WHERE Id = @dueRental;

SELECT @act = CONCAT(N'просрочка ', OverdueDays, N' дн., пеня ', Penalty, N' руб.')
  FROM dbo.vw_OverdueRentals
 WHERE RentalId = @dueRental;

INSERT INTO #Results VALUES (11, N'Просрочка рассчитывает пеню',
    N'просрочка 4 дн., пеня 600.00 руб.', ISNULL(@act, N'<не найдено>'),
    CASE WHEN @act = N'просрочка 4 дн., пеня 600.00 руб.' THEN N'PASS' ELSE N'FAIL' END);

/* ============ 12. Возврат после срока фиксирует пеню в журнале ============ */
DECLARE @details NVARCHAR(600) = NULL;

BEGIN TRY
    EXEC dbo.usp_ReturnEquipment @RentalId = @dueRental, @ReturnedTo = N'Смирнова О.И.',
         @Condition = N'Available', @Comment = N'Поздний возврат';

    SELECT TOP (1) @details = Details
      FROM dbo.AuditLog
     WHERE EntityId = @dueRental AND Action = N'Return'
     ORDER BY Id DESC;
END TRY
BEGIN CATCH
    SET @details = CONCAT(N'ошибка: ', ERROR_MESSAGE());
END CATCH

SET @act = ISNULL(@details, N'<запись не найдена>');
INSERT INTO #Results VALUES (12, N'Поздний возврат фиксирует пеню в журнале',
    N'в журнале есть «пеня: 600.00 руб.»', @act,
    CASE WHEN @details LIKE N'%пеня: 600.00 руб.%' THEN N'PASS' ELSE N'FAIL' END);

/* ============ ПРОТОКОЛ ============ */
SELECT CheckNo  AS [№],
       Title    AS [Проверка],
       Expected AS [Ожидалось],
       Actual   AS [Фактически],
       Verdict  AS [Вердикт]
  FROM #Results
 ORDER BY CheckNo;

SELECT COUNT(*)                                           AS [Всего проверок],
       SUM(CASE WHEN Verdict = N'PASS' THEN 1 ELSE 0 END)  AS [PASS],
       SUM(CASE WHEN Verdict = N'FAIL' THEN 1 ELSE 0 END)  AS [FAIL],
       CASE WHEN SUM(CASE WHEN Verdict = N'FAIL' THEN 1 ELSE 0 END) = 0
            THEN N'ИТОГ: все проверки пройдены'
            ELSE N'ИТОГ: есть проваленные проверки' END    AS [Итог]
  FROM #Results;

DROP TABLE #Results;
GO
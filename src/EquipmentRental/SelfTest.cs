using Microsoft.Data.SqlClient;

namespace EquipmentRental;

/// <summary>
/// Демонстрационный сценарий (--selftest): прогоняет проверки
/// через тот же код, что и приложение, и печатает протокол,
/// аналогичный db\04_checks.sql.
///
/// Нужен для защиты работы: показывает, что приложение и БД
/// вместе соблюдают бизнес-правила.
/// </summary>
public static class SelfTest
{
    public static int Run(RentalRepository repo, AppSettings settings)
    {
        var results = new List<(int No, string Title, string Expected, string Actual, bool Pass)>();
        var operatorName = "Иванов П.С.";

        Ui.Title("Самопроверка приложения (--selftest)");

        // Готовим условия: сбрасываем состояние и загружаем демо-данные.
        Ui.Info("Приводим БД к демонстрационному состоянию...");
        try
        {
            repo.ResetToDemo();
        }
        catch (Exception ex)
        {
            Ui.Error($"Не удалось подготовить БД: {ex.Message}");
            return 1;
        }

        var equipment = repo.ListEquipment();
        var free = equipment.FirstOrDefault(e => e.Status == "Available")
                    ?? throw new InvalidOperationException("Нет свободного оборудования для проверки.");
        var recipients = repo.ListRecipients();
        var recipient = recipients[0];

        /* 1 — обычная выдача */
        int rentalId = 0;
        try
        {
            rentalId = repo.RentEquipment(free.Id, recipient.Id, 5, operatorName, "Самопроверка");
            results.Add((1, "Выдача свободного оборудования", "выдача создана",
                $"создана выдача ID={rentalId}", rentalId > 0));
        }
        catch (Exception ex)
        {
            results.Add((1, "Выдача свободного оборудования", "выдача создана", ex.Message, false));
        }

        /* 2 — статус стал InUse */
        var afterRent = repo.ListEquipment().FirstOrDefault(e => e.Id == free.Id);
        results.Add((2, "После выдачи статус единицы = InUse", "InUse",
            afterRent?.Status ?? "<нет>", afterRent?.Status == "InUse"));

        /* 3 — повторная выдача занятой единицы */
        results.Add(TryExpectFail(3, "Повторная выдача занятой единицы запрещена",
            () => repo.RentEquipment(free.Id, recipients[^1].Id, 3, "Смирнова О.И.", null)));

        /* 4 — нельзя две активные выдачи в обход процедуры */
        results.Add(TryExpectFail(4, "Прямая вставка второй активной выдачи блокируется",
            () => repo.InsertRawRental(free.Id, recipients[^1].Id)));

        /* 5 — выдача списанного */
        var retired = equipment.FirstOrDefault(e => e.Status == "Retired");
        results.Add(TryExpectFail(5, "Списанное оборудование не выдаётся",
            () => repo.RentEquipment(retired?.Id ?? 4, recipient.Id, 3, operatorName, null)));

        /* 6 — выдача на обслуживании */
        var maintenance = equipment.FirstOrDefault(e => e.Status == "Maintenance");
        results.Add(TryExpectFail(6, "Оборудование на обслуживании не выдаётся",
            () => repo.RentEquipment(maintenance?.Id ?? 6, recipient.Id, 3, operatorName, null)));

        /* 7 — срок 0 дней */
        results.Add(TryExpectFail(7, "Срок проката 0 дней отклоняется",
            () => repo.RentEquipment(equipment[^1].Id, recipient.Id, 0, operatorName, null)));

        /* 8 — слишком длинный срок */
        results.Add(TryExpectFail(8, $"Срок больше {settings.MaxRentalDays} дней отклоняется",
            () => repo.RentEquipment(equipment[^1].Id, recipient.Id, settings.MaxRentalDays + 1, operatorName, null)));

        /* 9 — пустое имя оператора */
        results.Add(TryExpectFail(9, "Пустое имя оператора отклоняется",
            () => repo.RentEquipment(equipment[^1].Id, recipient.Id, 3, " ", null)));

        /* 10 — возврат в срок */
        string actual10;
        bool pass10;
        try
        {
            repo.ReturnEquipment(rentalId, operatorName, "Available", "Возврат в срок");
            var st = repo.ListEquipment().FirstOrDefault(e => e.Id == free.Id)?.Status;
            actual10 = st ?? "<нет>";
            pass10 = st == "Available";
        }
        catch (Exception ex)
        {
            actual10 = ex.Message;
            pass10 = false;
        }
        results.Add((10, "Возврат в срок освобождает оборудование", "Available", actual10, pass10));

        /* 11 — повторный возврат */
        results.Add(TryExpectFail(11, "Повторный возврат запрещён",
            () => repo.ReturnEquipment(rentalId, operatorName, "Available", null)));

        /* 12 — просрочка: пеня рассчитывается */
        string actual12;
        bool pass12;
        try
        {
            var due = equipment.FirstOrDefault(e => e.Id == equipment[^1].Id);
            var overdueRental = repo.RentEquipment(due!.Id, recipient.Id, 1, operatorName, "Проверка просрочки");
            repo.MakeOverdue(overdueRental, days: 4);

            var row = repo.ListActiveRentals().FirstOrDefault(r => r.RentalId == overdueRental);
            actual12 = row is null ? "<не найдено>" : $"просрочка {row.OverdueDays} дн., пеня {row.Penalty:N2} ₽";
            pass12 = row is not null && row.OverdueDays == 4 && row.Penalty == 4 * settings.DefaultPenaltyPerDay;
        }
        catch (Exception ex)
        {
            actual12 = ex.Message;
            pass12 = false;
        }
        results.Add((12, "Просрочка рассчитывает пеню", "4 дня и пеня 600,00 ₽", actual12, pass12));

        /* ---------------- Печать протокола ---------------- */
        Console.WriteLine();
        Console.WriteLine($"{"№",-3} {"Проверка",-50} {"Ожидалось",-22} {"Фактически",-40} Вердикт");
        Console.WriteLine(new string('-', 130));
        foreach (var r in results)
        {
            var verdict = r.Pass ? "PASS" : "FAIL";
            Console.ForegroundColor = r.Pass ? ConsoleColor.Green : ConsoleColor.Red;
            Console.WriteLine($"{r.No,-3} {Ui.Cut(r.Title, 50),-50} {Ui.Cut(r.Expected, 22),-22} {Ui.Cut(r.Actual, 40),-40} {verdict}");
            Console.ResetColor();
        }
        Console.WriteLine(new string('-', 130));

        // Проверки меняют данные, поэтому в конце возвращаем демонстрационное
        // состояние — после самопроверки меню выглядит как до её запуска.
        try
        {
            repo.ResetToDemo();
            Console.WriteLine("Состояние БД восстановлено: демонстрационные данные на месте.");
        }
        catch (Exception ex)
        {
            Ui.Warn($"Не удалось восстановить демо-данные: {ex.Message}");
        }

        var passed = results.Count(r => r.Pass);
        Console.WriteLine($"Всего: {results.Count}, PASS: {passed}, FAIL: {results.Count - passed}");

        if (passed == results.Count)
        {
            Ui.Ok("ИТОГ: все проверки пройдены.");
            return 0;
        }

        Ui.Error("ИТОГ: есть проваленные проверки.");
        return 3;
    }

    private static (int, string, string, string, bool) TryExpectFail(int no, string title, Action action)
    {
        try
        {
            action();
            return (no, title, "отклонено", "операция прошла (ОШИБКА)", false);
        }
        catch (SqlException ex)
        {
            return (no, title, "отклонено", $"отклонено: {ex.Message}", true);
        }
        catch (Exception ex)
        {
            return (no, title, "отклонено", $"ошибка: {ex.Message}", false);
        }
    }
}
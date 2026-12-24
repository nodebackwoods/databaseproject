using System.Globalization;
using System.Text;

namespace EquipmentRental;

public static class Program
{
    public static int Main(string[] args)
    {
        Console.OutputEncoding = Encoding.UTF8;
        CultureInfo.CurrentCulture = new CultureInfo("ru-RU");
        CultureInfo.CurrentUICulture = new CultureInfo("ru-RU");

        // Неинтерактивный режим для демонстрации и сдачи работы:
        //   EquipmentRental.exe --demo        показать отчёт по данным
        //   EquipmentRental.exe --selftest    прогнать сценарии выдачи/возврата
        bool isDemo = args.Any(a => a.Equals("--demo", StringComparison.OrdinalIgnoreCase));
        bool isSelfTest = args.Any(a => a.Equals("--selftest", StringComparison.OrdinalIgnoreCase));

        AppSettings settings;
        try
        {
            settings = AppSettings.Load(args, AppContext.BaseDirectory);
        }
        catch (Exception ex)
        {
            Ui.Error($"Не удалось прочитать настройки: {ex.Message}");
            return 1;
        }

        var repo = new RentalRepository(settings.ConnectionString);

        try
        {
            var info = repo.GetServerInfo();
            Ui.Title("Прокат оборудования — пункт выдачи");
            Console.WriteLine($"Подключение: {info.Server} / БД {info.Database} (SQL Server {info.Product})");
            Console.WriteLine();
        }
        catch (Exception ex)
        {
            Ui.Error("Не удалось подключиться к базе данных.");
            Console.WriteLine($"  Сервер: {settings.SafeConnectionString}");
            Console.WriteLine($"  Причина: {ex.Message}");
            Console.WriteLine();
            Console.WriteLine("Что проверить:");
            Console.WriteLine("  1) служба SQL Server запущена:  Get-Service 'MSSQL$SQLEXPRESS'");
            Console.WriteLine("  2) логин и пароль в appsettings.json (раздел SqlServer)");
            Console.WriteLine("  3) база развёрнута:            db\\setup_db.bat");
            Console.WriteLine("  4) диагностика окружения:      db\\check_env.bat");
            Console.WriteLine("  5) вход по учётке Windows: создайте src\\EquipmentRental\\appsettings.local.json");
            Console.WriteLine("     с содержимым {\"SqlServer\":{\"User\":\"\",\"Password\":\"\"}}");
            return 2;
        }

        if (isSelfTest)
            return SelfTest.Run(repo, settings);

        if (isDemo)
        {
            RenderEquipmentTable(repo.ListEquipment());
            RenderActiveRentals(repo.ListActiveRentals());
            return 0;
        }

        return RunMenu(repo, settings);
    }

    private static int RunMenu(RentalRepository repo, AppSettings settings)
    {
        while (true)
        {
            Ui.Title("Главное меню");
            Console.WriteLine("  1 — список оборудования");
            Console.WriteLine("  2 — выдать оборудование");
            Console.WriteLine("  3 — принять оборудование (возврат)");
            Console.WriteLine("  4 — активные выдачи и просрочки");
            Console.WriteLine("  5 — история получателя");
            Console.WriteLine("  6 — журнал действий");
            Console.WriteLine("  0 — выход");
            Console.WriteLine();

            var choice = Ui.Ask("Выбор");

            // null означает конец ввода (перенаправленный поток или Ctrl+Z):
            // выходим, чтобы приложение не зациклилось.
            if (choice is null || choice == "0")
                return 0;

            Console.WriteLine();

            try
            {
                switch (choice)
                {
                    case "1": MenuEquipment(repo); break;
                    case "2": MenuRent(repo, settings); break;
                    case "3": MenuReturn(repo); break;
                    case "4": MenuActive(repo); break;
                    case "5": MenuHistory(repo); break;
                    case "6": MenuAudit(repo); break;
                    default: Ui.Warn("Неизвестный пункт меню."); break;
                }
            }
            catch (Microsoft.Data.SqlClient.SqlException ex)
            {
                // Бизнес-ошибки из THROW приходят с номером 50001…50999.
                Ui.Error($"Операция отклонена БД: {ex.Message}");
            }
            catch (Exception ex)
            {
                Ui.Error($"Ошибка: {ex.Message}");
            }

            Ui.Pause();
        }
    }

    /* ---------------- Экраны ---------------- */

    private static void MenuEquipment(RentalRepository repo)
    {
        Ui.Title("Оборудование");
        Console.WriteLine("Фильтр по статусу: 1 — только свободные, 2 — только выданные,");
        Console.WriteLine("                   3 — на обслуживании, 4 — списанные, Enter — все");
        var f = Ui.Ask("Статус");

        string? status = f switch
        {
            "1" => "Available",
            "2" => "InUse",
            "3" => "Maintenance",
            "4" => "Retired",
            _   => null
        };

        RenderEquipmentTable(repo.ListEquipment(status));
    }

    private static void MenuRent(RentalRepository repo, AppSettings settings)
    {
        Ui.Title("Выдача оборудования");

        RenderEquipmentTable(repo.ListEquipment("Available"));
        var equipmentId = Ui.AskInt("Id оборудования");
        if (equipmentId is null) return;

        var recipients = repo.ListRecipients();
        Console.WriteLine();
        Console.WriteLine("  Получатели:");
        foreach (var r in recipients)
            Console.WriteLine($"   {r.Id,3}  {r.FullName}  ({r.GroupName}, {r.StudentCardNumber})");

        var recipientId = Ui.AskInt("Id получателя");
        if (recipientId is null) return;

        var days = Ui.AskInt($"Срок проката в днях (1…{settings.MaxRentalDays})");
        if (days is null) return;

        var issuedBy = Ui.AskRequired("Кто выдаёт (ФИО оператора)", settings.MinOperatorNameLength);
        if (issuedBy is null) return;

        var comment = Ui.AskOptional("Комментарий");

        var rentalId = repo.RentEquipment(equipmentId.Value, recipientId.Value, days.Value, issuedBy, comment);

        Ui.Ok($"Выдача оформлена. Номер выдачи: {rentalId}.");
        Console.WriteLine($"Срок возврата: {DateTime.Now.AddDays(days.Value):dd.MM.yyyy}");
    }

    private static void MenuReturn(RentalRepository repo)
    {
        Ui.Title("Возврат оборудования");

        var active = repo.ListActiveRentals();
        if (active.Count == 0)
        {
            Ui.Info("Активных выдач нет.");
            return;
        }

        RenderActiveRentals(active);

        var rentalId = Ui.AskInt("Номер выдачи для возврата");
        if (rentalId is null) return;

        Console.WriteLine("Состояние при возврате: 1 — рабочее, 2 — требует проверки, 3 — неисправно");
        var condition = Ui.Ask("Состояние") switch
        {
            "2" => "Maintenance",
            "3" => "Retired",
            _   => "Available"
        };

        var returnedTo = Ui.AskRequired("Кто принимает (ФИО)", 3);
        if (returnedTo is null) return;

        var penalty = repo.ReturnEquipment(rentalId.Value, returnedTo, condition, null);

        Ui.Ok("Возврат оформлен.");
        if (penalty > 0)
            Ui.Warn($"Начислена пеня за просрочку: {penalty:N2} ₽");
    }

    private static void MenuActive(RentalRepository repo)
    {
        Ui.Title("Активные выдачи");
        RenderActiveRentals(repo.ListActiveRentals());

        var (count, total) = repo.GetOverdueSummary();
        Console.WriteLine();
        if (count == 0)
            Ui.Ok("Просроченных выдач нет.");
        else
            Ui.Warn($"Просрочено выдач: {count}. Суммарная пеня: {total:N2} ₽");
    }

    private static void MenuHistory(RentalRepository repo)
    {
        Ui.Title("История получателя");

        var recipients = repo.ListRecipients();
        foreach (var r in recipients)
            Console.WriteLine($"   {r.Id,3}  {r.FullName}  ({r.GroupName})");

        var id = Ui.AskInt("Id получателя");
        if (id is null) return;

        var history = repo.GetRecipientHistory(id.Value);
        Console.WriteLine();
        if (history.Count == 0)
        {
            Ui.Info("Выдач у получателя нет.");
            return;
        }

        Console.WriteLine($"{"№",-4} {"Оборудование",-34} {"Выдано",-11} {"Срок",-11} {"Возврат",-11} {"Пеня",10}  Состояние");
        Console.WriteLine(new string('-', 104));
        foreach (var h in history)
        {
            Console.WriteLine($"{h.RentalId,-4} {Ui.Cut(h.EquipmentName, 34),-34} " +
                              $"{h.IssuedAt:dd.MM.yyyy} {h.DueAt:dd.MM.yyyy} " +
                              $"{(h.ReturnedAt is null ? "—" : h.ReturnedAt.Value.ToString("dd.MM.yyyy")),-11} " +
                              $"{h.Penalty,10:N2}  {h.State}");
        }
    }

    private static void MenuAudit(RentalRepository repo)
    {
        Ui.Title("Журнал действий (последние 20)");

        var rows = repo.GetAuditTail(20);
        if (rows.Count == 0)
        {
            Ui.Info("Журнал пуст.");
            return;
        }

        foreach (var (loggedAt, action, details, performedBy) in rows)
            Console.WriteLine($"{loggedAt:dd.MM.yyyy HH:mm:ss}  {action,-8} {Ui.Cut(details, 78),-78} [{performedBy}]");
    }

    /* ---------------- Таблицы ---------------- */

    private static void RenderEquipmentTable(List<EquipmentRow> rows)
    {
        Console.WriteLine();
        Console.WriteLine($"{"Id",-4} {"Инв. №",-9} {"Наименование",-36} {"Категория",-14} {"Ставка",9} {"Статус",-14} Кому выдано");
        Console.WriteLine(new string('-', 128));

        foreach (var e in rows)
        {
            var holder = e.CurrentHolder is null
                ? ""
                : $"{Ui.Cut(e.CurrentHolder, 22)} до {e.CurrentDueAt:dd.MM.yyyy}";
            Console.WriteLine($"{e.Id,-4} {e.InventoryNumber,-9} {Ui.Cut(e.Name, 36),-36} " +
                              $"{Ui.Cut(e.CategoryName, 14),-14} {e.DailyRate,9:N2} {e.StatusRu,-14} {holder}");
        }

        Console.WriteLine($"Всего единиц: {rows.Count}");
    }

    private static void RenderActiveRentals(List<RentalRow> rows)
    {
        Console.WriteLine();
        if (rows.Count == 0)
        {
            Ui.Info("Активных выдач нет.");
            return;
        }

        Console.WriteLine($"{"№",-4} {"Инв. №",-9} {"Оборудование",-30} {"Получатель",-24} {"Группа",-9} {"Срок",-11} {"Просрочка",9} {"Пеня",10}");
        Console.WriteLine(new string('-', 128));

        foreach (var r in rows)
        {
            var overdue = r.IsOverdue ? $"{r.OverdueDays} дн." : "—";
            Console.WriteLine($"{r.RentalId,-4} {r.InventoryNumber,-9} {Ui.Cut(r.EquipmentName, 30),-30} " +
                              $"{Ui.Cut(r.RecipientName, 24),-24} {r.GroupName,-9} {r.DueAt:dd.MM.yyyy} " +
                              $"{overdue,9} {r.Penalty,10:N2}");
        }
    }
}
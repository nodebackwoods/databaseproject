namespace EquipmentRental;

/// <summary>Помощники консольного интерфейса: заголовки, ввод, цвета.</summary>
public static class Ui
{
    private const int Line = 72;

    public static void Title(string text)
    {
        Console.WriteLine();
        Console.ForegroundColor = ConsoleColor.Cyan;
        Console.WriteLine(text);
        Console.WriteLine(new string('=', Line));
        Console.ResetColor();
    }

    public static void Ok(string text)
    {
        Console.ForegroundColor = ConsoleColor.Green;
        Console.WriteLine($"  [OK] {text}");
        Console.ResetColor();
    }

    public static void Warn(string text)
    {
        Console.ForegroundColor = ConsoleColor.Yellow;
        Console.WriteLine($"  [!] {text}");
        Console.ResetColor();
    }

    public static void Error(string text)
    {
        Console.ForegroundColor = ConsoleColor.Red;
        Console.WriteLine($"  [X] {text}");
        Console.ResetColor();
    }

    public static void Info(string text) => Console.WriteLine($"  {text}");

    public static void Pause()
    {
        Console.WriteLine();
        Console.Write("Нажмите Enter...");
        Console.ReadLine();
    }

    public static string? Ask(string label)
    {
        Console.Write($"{label}: ");
        return Console.ReadLine()?.Trim();
    }

    public static int? AskInt(string label)
    {
        var raw = Ask(label);
        if (string.IsNullOrWhiteSpace(raw))
        {
            Warn("Ввод отменён.");
            return null;
        }

        if (!int.TryParse(raw, out var value))
        {
            Error($"«{raw}» — не целое число.");
            return null;
        }

        return value;
    }

    public static string? AskRequired(string label, int minLength)
    {
        var raw = Ask(label);
        if (string.IsNullOrWhiteSpace(raw) || raw.Length < minLength)
        {
            Error($"Значение должно быть не короче {minLength} символов.");
            return null;
        }

        return raw;
    }

    public static string? AskOptional(string label)
    {
        var raw = Ask($"{label} (необязательно)");
        return string.IsNullOrWhiteSpace(raw) ? null : raw;
    }

    public static string Cut(string? text, int width)
    {
        if (string.IsNullOrEmpty(text)) return string.Empty;
        if (text.Length <= width) return text;
        return text[..(width - 1)] + "…";
    }
}
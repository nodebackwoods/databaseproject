using Microsoft.Extensions.Configuration;

namespace EquipmentRental;

/// <summary>
/// Настройки подключения и бизнес-правил.
///
/// Источники (в порядке возрастания приоритета):
///   1. appsettings.json — вложенные разделы SqlServer / Rules;
///   2. appsettings.local.json — локальные переопределения, вне репозитория;
///   3. переменные окружения с префиксом EQUIPMENTRENTAL_
///      (например, EQUIPMENTRENTAL_SqlServer__Password);
///   4. аргументы командной строки — допускаются как вложенные,
///      так и плоские имена: --SqlServer:Server=... или --Server=...
///
/// Для удобства поддерживаются оба варианта имён: "SqlServer:Server"
/// и просто "Server". Если ключ не найден, берётся значение по умолчанию.
/// </summary>
public sealed class AppSettings
{
    public string ConnectionString { get; }

    /// <summary>Строка подключения без пароля — для вывода на экран.</summary>
    public string SafeConnectionString { get; }

    public int MaxRentalDays { get; }
    public decimal DefaultPenaltyPerDay { get; }
    public int MinOperatorNameLength { get; }

    private AppSettings(string connectionString, string safeConnectionString,
                        int maxRentalDays, decimal penalty, int minName)
    {
        ConnectionString = connectionString;
        SafeConnectionString = safeConnectionString;
        MaxRentalDays = maxRentalDays;
        DefaultPenaltyPerDay = penalty;
        MinOperatorNameLength = minName;
    }

    public static AppSettings Load(string[] args, string basePath)
    {
        var config = new ConfigurationBuilder()
            .SetBasePath(basePath)
            .AddJsonFile("appsettings.json", optional: true, reloadOnChange: false)
            // Локальные переопределения — вне репозитория (.gitignore).
            // Здесь держат реальный пароль сервера, чтобы он не попал в git.
            .AddJsonFile("appsettings.local.json", optional: true, reloadOnChange: false)
            .AddEnvironmentVariables("EQUIPMENTRENTAL_")
            .AddCommandLine(args)
            .Build();

        // Ключ может лежать во вложенном разделе (SqlServer:Server)
        // или быть плоским (Server). Проверяем оба варианта.
        string? Get(string section, string key)
        {
            var nested = config[$"{section}:{key}"];
            if (!string.IsNullOrWhiteSpace(nested))
                return nested;

            var flat = config[key];
            return string.IsNullOrWhiteSpace(flat) ? null : flat;
        }

        var dataSource = Get("SqlServer", "Server") ?? @".\SQLEXPRESS";
        var database   = Get("SqlServer", "Database") ?? "EquipmentRental";
        var user       = Get("SqlServer", "User");
        var password   = Get("SqlServer", "Password");
        var trustCert  = !string.Equals(Get("SqlServer", "TrustServerCertificate"), "false",
                                        StringComparison.OrdinalIgnoreCase);

        var builder = new Microsoft.Data.SqlClient.SqlConnectionStringBuilder
        {
            DataSource = dataSource,
            InitialCatalog = database,
            TrustServerCertificate = trustCert,
            Encrypt = false,
            ConnectTimeout = int.TryParse(Get("SqlServer", "ConnectTimeoutSeconds"), out var t) ? t : 15
        };

        if (!string.IsNullOrWhiteSpace(user))
        {
            builder.UserID = user;
            builder.Password = password ?? string.Empty;
        }
        else
        {
            // Пользователь не задан — Windows-аутентификация.
            builder.IntegratedSecurity = true;
        }

        int IntOrDefault(string key, int fallback) =>
            int.TryParse(Get("Rules", key), out var v) ? v : fallback;

        decimal DecOrDefault(string key, decimal fallback) =>
            decimal.TryParse(Get("Rules", key),
                System.Globalization.NumberStyles.Any,
                System.Globalization.CultureInfo.InvariantCulture, out var v) ? v : fallback;

        return new AppSettings(
            builder.ConnectionString,
            new Microsoft.Data.SqlClient.SqlConnectionStringBuilder(builder.ConnectionString)
            {
                Password = string.Empty
            }.ConnectionString,
            IntOrDefault("MaxRentalDays", 90),
            DecOrDefault("DefaultPenaltyPerDay", 150m),
            IntOrDefault("MinOperatorNameLength", 3));
    }
}
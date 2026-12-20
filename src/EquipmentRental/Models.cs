namespace EquipmentRental;

/// <summary>Модели предметной области.</summary>
public sealed record EquipmentRow(
    int Id,
    string InventoryNumber,
    string Name,
    string? Model,
    string CategoryName,
    decimal DailyRate,
    string Status,
    string? CurrentHolder,
    DateTime? CurrentDueAt)
{
    public string StatusRu => Status switch
    {
        "Available"   => "свободно",
        "InUse"       => "выдано",
        "Maintenance" => "обслуживание",
        "Retired"     => "списано",
        _             => Status
    };
}

public sealed record RecipientRow(int Id, string FullName, string StudentCardNumber, string GroupName, string? Phone);

public sealed record RentalRow(
    int RentalId,
    string InventoryNumber,
    string EquipmentName,
    string RecipientName,
    string GroupName,
    DateTime IssuedAt,
    DateTime DueAt,
    int OverdueDays,
    decimal Penalty)
{
    public bool IsOverdue => OverdueDays > 0;
}

public sealed record HistoryRow(
    int RentalId,
    string EquipmentName,
    DateTime IssuedAt,
    DateTime DueAt,
    DateTime? ReturnedAt,
    decimal Penalty,
    string IssuedBy,
    string? ReturnedTo)
{
    public string State => ReturnedAt is null ? "на руках" : "возвращено";
}
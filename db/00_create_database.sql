/*
  00_create_database.sql
  Создание базы данных для варианта 02 «Прокат оборудования».
  Скрипт безопасен для повторного запуска: существующая БД не удаляется.

  Запуск:
    sqlcmd -S .\SQLEXPRESS -U sa -P *** -C -i db\00_create_database.sql
*/

IF DB_ID(N'EquipmentRental') IS NULL
BEGIN
    CREATE DATABASE EquipmentRental
        COLLATE Cyrillic_General_CI_AS;
    PRINT N'База данных EquipmentRental создана.';
END
ELSE
BEGIN
    PRINT N'База данных EquipmentRental уже существует.';
END
GO
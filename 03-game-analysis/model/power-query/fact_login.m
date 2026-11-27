let
    Source = Excel.Workbook(File.Contents("C:\Users\hoangnt5\Downloads\[Gamota] Bài test chuyên môn - Business Intelligence Executive.xlsx"), null, true),
    #"logins-data-sample_Sheet" = Source{[Item="logins-data-sample",Kind="Sheet"]}[Data],
    #"Promoted Headers" = Table.PromoteHeaders(#"logins-data-sample_Sheet", [PromoteAllScalars=true]),
    #"Changed Type" = Table.TransformColumnTypes(#"Promoted Headers",{{"user_id", type text}, {"created_date", type date}, {"first_login_date", type date}}),
    #"Removed Columns" = Table.RemoveColumns(#"Changed Type",{"Column4", "Column5"}),
    #"Inserted Month" = Table.AddColumn(#"Removed Columns", "Month", each Date.Month([first_login_date]), Int64.Type),
    #"Renamed Columns" = Table.RenameColumns(#"Inserted Month",{{"Month", "first_login_month"}}),
    #"Removed Blank Rows" = Table.SelectRows(#"Renamed Columns", each not List.IsEmpty(List.RemoveMatchingItems(Record.FieldValues(_), {"", null}))),
    #"Removed Duplicates" = Table.Distinct(#"Removed Blank Rows", {"created_date", "user_id"}),
    #"Added Custom" = Table.AddColumn(#"Removed Duplicates", "duration_day", each [created_date]-[first_login_date]),
    #"Changed Type1" = Table.TransformColumnTypes(#"Added Custom",{{"duration_day", Int64.Type}}),
    #"Added Conditional Column" = Table.AddColumn(#"Changed Type1", "returning_check", each if [duration_day] > 0 then 1 else 0),
    #"Added Conditional Column1" = Table.AddColumn(#"Added Conditional Column", "new_user_day", each if [created_date] = [first_login_date] then 1 else 0),
    #"Inserted Start of Month" = Table.AddColumn(#"Added Conditional Column1", "Start of Month", each Date.StartOfMonth([first_login_date]), type date),
    #"Renamed Columns1" = Table.RenameColumns(#"Inserted Start of Month",{{"Start of Month", "cohort_month"}}),
    #"Changed Type2" = Table.TransformColumnTypes(#"Renamed Columns1",{{"returning_check", Int64.Type}, {"new_user_day", Int64.Type}})
in
    #"Changed Type2"

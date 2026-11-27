let
    Source = Excel.Workbook(
        File.Contents("C:\Users\hoangnt5\Downloads\[Gamota] Bài test chuyên môn - Business Intelligence Executive.xlsx"),
        null,
        true
    ),

    #"game-transaction-data-sample_Sheet" =
        Source{[Item="game-transaction-data-sample", Kind="Sheet"]}[Data],

    #"Promoted Headers" =
        Table.PromoteHeaders(#"game-transaction-data-sample_Sheet", [PromoteAllScalars=true]),

    #"Changed Type" =
        Table.TransformColumnTypes(
            #"Promoted Headers",
            {
                {"created_date", type date},
                {"transaction_id", type text},
                {"transaction_type", type text},
                {"transaction_amount", Int64.Type},
                {"user_id", type text},
                {"first_login_date", type date}
            }
        ),

    #"Trimmed Text" =
        Table.TransformColumns(
            #"Changed Type",
            {
                {"transaction_id", each if _ = null then null else Text.Trim(_), type text},
                {"transaction_type", each if _ = null then null else Text.Trim(_), type text},
                {"user_id", each if _ = null then null else Text.Trim(_), type text}
            }
        ),

    #"Added Cohort Month" =
        Table.AddColumn(
            #"Trimmed Text",
            "cohort_month",
            each Date.StartOfMonth(Date.From([first_login_date])),
            type date
        ),

    #"Added Days Since First Login To Txn" =
        Table.AddColumn(
            #"Added Cohort Month",
            "days_since_first_login_to_txn",
            each Duration.Days(Date.From([created_date]) - Date.From([first_login_date])),
            Int64.Type
        ),

    #"Added Payer Age Bucket" =
        Table.AddColumn(
            #"Added Days Since First Login To Txn",
            "payer_age_bucket",
            each
                if [days_since_first_login_to_txn] = null then null
                else if [days_since_first_login_to_txn] < 0 then "Invalid"
                else if [days_since_first_login_to_txn] = 0 then "D0"
                else if [days_since_first_login_to_txn] <= 7 then "D1-D7"
                else if [days_since_first_login_to_txn] <= 30 then "D8-D30"
                else if [days_since_first_login_to_txn] <= 90 then "D31-D90"
                else "D90+",
            type text
        ),

    #"Added Transaction Type Clean" =
        Table.AddColumn(
            #"Added Payer Age Bucket",
            "transaction_type_clean",
            each if [transaction_type] = null then null else Text.Lower(Text.Trim([transaction_type])),
            type text
        ),

    #"Added Is Valid Transaction" =
        Table.AddColumn(
            #"Added Transaction Type Clean",
            "is_valid_transaction",
            each
                if [transaction_id] <> null
                    and [transaction_id] <> ""
                    and [transaction_amount] <> null
                    and [transaction_amount] > 0
                    and [user_id] <> null
                    and [user_id] <> ""
                    and [created_date] <> null
                    and [first_login_date] <> null
                then 1
                else 0,
            Int64.Type
        ),

    #"Added Is Same Day Payment" =
        Table.AddColumn(
            #"Added Is Valid Transaction",
            "is_same_day_payment",
            each if [days_since_first_login_to_txn] = 0 then 1 else 0,
            Int64.Type
        ),

    #"Added Transaction Year" =
        Table.AddColumn(
            #"Added Is Same Day Payment",
            "transaction_year",
            each Date.Year([created_date]),
            Int64.Type
        ),

    #"Added Transaction Month Number" =
        Table.AddColumn(
            #"Added Transaction Year",
            "transaction_month_number",
            each Date.Month([created_date]),
            Int64.Type
        ),

    #"Added Transaction Year Month" =
        Table.AddColumn(
            #"Added Transaction Month Number",
            "transaction_year_month",
            each Date.ToText([created_date], "yyyy-MM"),
            type text
        ),

    #"Added Transaction Year Month Sort" =
        Table.AddColumn(
            #"Added Transaction Year Month",
            "transaction_year_month_sort",
            each Date.Year([created_date]) * 100 + Date.Month([created_date]),
            Int64.Type
        ),

    #"Reordered Columns" =
        Table.ReorderColumns(
            #"Added Transaction Year Month Sort",
            {
                "created_date",
                "transaction_id",
                "transaction_type",
                "transaction_type_clean",
                "transaction_amount",
                "user_id",
                "first_login_date",
                "cohort_month",
                "days_since_first_login_to_txn",
                "payer_age_bucket",
                "is_valid_transaction",
                "is_same_day_payment",
                "transaction_year",
                "transaction_month_number",
                "transaction_year_month",
                "transaction_year_month_sort"
            }
        )
in
    #"Reordered Columns"

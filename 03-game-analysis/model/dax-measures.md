# DAX measures

Xuất nguyên văn từ model Power BI.

## Core KPI (Calculation_1)

### All Active User

```dax
DISTINCTCOUNT ( fact_login[user_id] )
```

### Login Records

```dax
COUNTROWS ( fact_login )
```

### New Users

```dax
CALCULATE (
    DISTINCTCOUNT ( fact_login[user_id] ),
   fact_login[new_user_day] = 1
)
```

### Return User

```dax
CALCULATE (
    DISTINCTCOUNT ( fact_login[user_id]),
    fact_login[returning_check] = 1
)
```

### Rev

```dax
CALCULATE (
    SUM ( Fact_Transaction[transaction_amount] ),
    Fact_Transaction[is_valid_transaction] = 1
)
```

### transactions

```dax
CALCULATE (
    DISTINCTCOUNT ( Fact_Transaction[transaction_id] ),
    Fact_Transaction[is_valid_transaction] = 1
)
```

### Unique Payers

```dax
CALCULATE (
    DISTINCTCOUNT ( Fact_Transaction[user_id] ),
    Fact_Transaction[is_valid_transaction] = 1
)
```

### Payer CVR

```dax
DIVIDE ( [Unique Payers], [All Active User] )
```

### Rev/User

```dax
DIVIDE ( [Rev], [All Active User] )
```

### Avg Payer

```dax
DIVIDE ( [Rev], [Unique Payers] )
```

### Avg Transaction

```dax
DIVIDE ( [Rev], [transactions] )
```

### Rev_Share %

```dax
DIVIDE (
    [Rev],
    CALCULATE ( [Rev], ALL ( Fact_Transaction[transaction_type_clean] ) )
)
```

### Transaction_Share %

```dax
DIVIDE (
    [transactions],
    CALCULATE ( [transactions], ALL ( Fact_Transaction[transaction_type_clean] ) )
)
```

### Rev_per_payer

```dax
DIVIDE ( [Rev], [Unique Payers] )
```

### Same day payment user

```dax
CALCULATE (
    DISTINCTCOUNT ( Fact_Transaction[user_id] ),
    Fact_Transaction[is_valid_transaction] = 1,
    Fact_Transaction[is_same_day_payment] = 1
)
```

### Same Day Payment Rate

```dax
DIVIDE ( [Same day payment user], [New Users] )
```

### Revenue D0-D7

```dax
CALCULATE (
    [Rev],
    Fact_Transaction[payer_age_bucket] IN { "D0", "D1-D7" }
)
```

### Revenue D31+

```dax
CALCULATE (
    [Rev],
    Fact_Transaction[payer_age_bucket] IN { "D31-D90", "D90+" }
)
```

### % Revenue D0-D7

```dax
DIVIDE ( [Revenue D0-D7], [Rev] )
```

### %Revenue D31+

```dax
DIVIDE ( [Revenue D31+], [Rev] )
```

### Cohort Revenue

```dax
[Rev]
```

### Gap user scale

```dax
[All Active User]-[Return User]-[New Users]
```

### Trans/User

```dax
DIVIDE([transactions],[All Active User])
```

### Revenue D7+ (<30)

```dax
CALCULATE (
    [Rev],
    Fact_Transaction[payer_age_bucket] IN { "D8-D30" }
)
```

### Avg Daily Rev

```dax
AVERAGE(fact_transaction[transaction_amount])
```

## So sánh tuần trước / tháng trước (Calculation_2)

### Revenue PM

```dax
CALCULATE ( [Rev], DATEADD ( 'Dim Date'[Date], -1, MONTH ) )
```

### Revenue MoM %

```dax
DIVIDE ( [Rev] - [Revenue PM], [Revenue PM] )
```

### All User PW

```dax
CALCULATE (
    [All Active User],
    DATEADD ( 'Dim Date'[Date], -7, DAY )
)
```

### All Active User WoW %

```dax
DIVIDE ( [All Active User] - [All User PW], [All User PW] )
```

### Payers PM

```dax
CALCULATE ( [Unique Payers], DATEADD ( 'Dim Date'[Date], -1, MONTH ) )
```

### Payers MoM %

```dax
DIVIDE ( [Unique Payers] - [Payers PM], [Payers PM] )
```

### % User Display

```dax
VAR WoWChange = [All Active User WoW %]
VAR PercentageText = FORMAT( ABS( WoWChange ), "0.0%" )
RETURN
    IF(
        WoWChange > 0,
        UNICHAR(9650) & " " & PercentageText & " with PW",
        IF(
            WoWChange < 0,
            UNICHAR(9660) & " " & PercentageText & " with PW",
            "- with PW"
        )
    )
```

### Color up User

```dax
VAR UserChange = [All Active User WoW %]
RETURN
    IF(
        ISBLANK(UserChange),
        "#808080",
        IF(
            UserChange > 0,
            "#16A34A",
            IF(
                UserChange < 0,
                "#DC2626",
                "#808080"
            )
        )
    )
```

### New User PW

```dax
CALCULATE (
    [New Users],
    DATEADD ( 'Dim Date'[Date], -7, DAY )
)
```

### New User WoW

```dax
DIVIDE([New Users]-[New User PW],[New User PW])
```

### % New User Display

```dax
VAR WoWChange = [New User WoW]
VAR PercentageText = FORMAT( ABS( WoWChange ), "0.0%" )
RETURN
    IF(
        WoWChange > 0,
        UNICHAR(9650) & " " & PercentageText & " with PW",
        IF(
            WoWChange < 0,
            UNICHAR(9660) & " " & PercentageText & " with PW",
            "- with PW"
        )
    )
```

### Color up New User

```dax
VAR Change = [New User WoW]
RETURN
    IF(
        ISBLANK(Change),
        "#808080",
        IF(
            Change > 0,
            "#16A34A",
            IF(
                Change < 0,
                "#DC2626",
                "#808080"
            )
        )
    )
```

### Unique Payers PW

```dax
CALCULATE (
    [Unique Payers],
    DATEADD ( 'Dim Date'[Date], -7, DAY )
)
```

### Unique Payers WoW

```dax
DIVIDE([Unique Payers]-[Unique Payers PW],[Unique Payers PW])
```

### % Unique User Display

```dax
VAR WoWChange = [Unique Payers WoW]
VAR PercentageText = FORMAT( ABS( WoWChange ), "0.0%" )
RETURN
    IF(
        WoWChange > 0,
        UNICHAR(9650) & " " & PercentageText & " with PW",
        IF(
            WoWChange < 0,
            UNICHAR(9660) & " " & PercentageText & " with PW",
            "- with PW"
        )
    )
```

### Color up Unique User

```dax
VAR Change = [Unique Payers WoW]
RETURN
    IF(
        ISBLANK(Change),
        "#808080",
        IF(
            Change > 0,
            "#16A34A",
            IF(
                Change < 0,
                "#DC2626",
                "#808080"
            )
        )
    )
```

### Rev PW

```dax
CALCULATE (
    [Rev],
    DATEADD ( 'Dim Date'[Date], -7, DAY )
)
```

### % Rev Display

```dax
VAR WoWChange = [% Rev WoW]
VAR PercentageText = FORMAT( ABS( WoWChange ), "0.0%" )
RETURN
    IF(
        WoWChange > 0,
        UNICHAR(9650) & " " & PercentageText & " with PW",
        IF(
            WoWChange < 0,
            UNICHAR(9660) & " " & PercentageText & " with PW",
            "- with PW"
        )
    )
```

### % Rev WoW

```dax
DIVIDE([Rev]-[Rev PW],[Rev PW])
```

### Color up Rev

```dax
VAR Change = [% Rev WoW]
RETURN
    IF(
        ISBLANK(Change),
        "#808080",
        IF(
            Change > 0,
            "#16A34A",
            IF(
                Change < 0,
                "#DC2626",
                "#808080"
            )
        )
    )
```

### Transactions PW

```dax
CALCULATE (
    [transactions],
    DATEADD ( 'Dim Date'[Date], -7, DAY )
)
```

### % Transaction WoW

```dax
DIVIDE([transactions]-[Transactions PW],[Transactions PW])
```

### % Transaction Display

```dax
VAR WoWChange = [% Transaction WoW]
VAR PercentageText = FORMAT( ABS( WoWChange ), "0.0%" )
RETURN
    IF(
        WoWChange > 0,
        UNICHAR(9650) & " " & PercentageText & " with PW",
        IF(
            WoWChange < 0,
            UNICHAR(9660) & " " & PercentageText & " with PW",
            "- with PW"
        )
    )
```

### Color up Transaction

```dax
VAR Change = [% Transaction WoW]
RETURN
    IF(
        ISBLANK(Change),
        "#808080",
        IF(
            Change > 0,
            "#16A34A",
            IF(
                Change < 0,
                "#DC2626",
                "#808080"
            )
        )
    )
```

### Return_User PW

```dax
CALCULATE (
    [Return User],
    DATEADD ( 'Dim Date'[Date], -7, DAY )
)
```

### % Return_User WoW

```dax
DIVIDE([Return User]-[Return_User PW],[Return_User PW])
```

### % Return_User Display

```dax
VAR WoWChange = [% Return_User WoW]
VAR PercentageText = FORMAT( ABS( WoWChange ), "0.0%" )
RETURN
    IF(
        WoWChange > 0,
        UNICHAR(9650) & " " & PercentageText & " with PW",
        IF(
            WoWChange < 0,
            UNICHAR(9660) & " " & PercentageText & " with PW",
            "- with PW"
        )
    )
```

### Color up Return User

```dax
VAR Change = [% Return_User WoW]
RETURN
    IF(
        ISBLANK(Change),
        "#808080",
        IF(
            Change > 0,
            "#16A34A",
            IF(
                Change < 0,
                "#DC2626",
                "#808080"
            )
        )
    )
```

## Retention (Calculation_3)

### D1 Retained Users

```dax
CALCULATE (
    DISTINCTCOUNT ( fact_login[user_id]),
    fact_login[duration_day] = 1
)
```

### D3 Retained Users

```dax
CALCULATE (
    DISTINCTCOUNT ( fact_login[user_id]),
    fact_login[duration_day] = 3
)
```

### D7 Retained Users

```dax
CALCULATE (
    DISTINCTCOUNT ( fact_login[user_id]),
    fact_login[duration_day] = 7
)
```

### D14 Retained Users

```dax
CALCULATE (
    DISTINCTCOUNT ( fact_login[user_id]),
    fact_login[duration_day] = 14
)
```

### D30 Retained Users

```dax
CALCULATE (
    DISTINCTCOUNT ( fact_login[user_id]),
    fact_login[duration_day] = 30
)
```

### D1 Retention Rate

```dax
DIVIDE ( [D1 Retained Users], [New Users] )
```

### D3 Retention Rate

```dax
DIVIDE ( [D3 Retained Users], [New Users] )
```

### D7 Retention Rate

```dax
DIVIDE ( [D7 Retained Users], [New Users] )
```

### D14 Retention Rate

```dax
DIVIDE ( [D14 Retained Users], [New Users] )
```

### D30 Retention Rate

```dax
DIVIDE ( [D30 Retained Users], [New Users] )
```

### Users Retained Within 7 Days

```dax
CALCULATE (
    DISTINCTCOUNT ( fact_login[user_id] ),
    fact_login[duration_day] >= 1,
    fact_login[duration_day] <= 7
)
```

### 7D Return Rate

```dax
DIVIDE ( [Users Retained Within 7 Days], [New Users] )
```

### Users Retained Within 30 Days

```dax
CALCULATE (
    DISTINCTCOUNT ( fact_login[user_id] ),
    fact_login[duration_day] >= 1,
    fact_login[duration_day]= 30
)
```

### 30D Return Rate

```dax
DIVIDE ( [Users Retained Within 30 Days], [New Users] )
```

# DAX measures

Xuất nguyên văn từ model Power BI.

## Orders

### Total Revenue

```dax
SUM(Orders[Sales])
```

### LY Revenue

```dax
CALCULATE([Total Revenue], SAMEPERIODLASTYEAR('Calendar'[Date]))
```

### Revenue YoY%

```dax
DIVIDE([Total Revenue] - [LY Revenue], [LY Revenue])
```

### Total Profit

```dax
SUM(Orders[Profit])
```

### Profit Margin

```dax
DIVIDE([Total Profit], [Total Revenue])
```

### Total Customers

```dax
DISTINCTCOUNT(Orders[Customer ID])
```

### Return Rate

```dax
DIVIDE(COUNTROWS('Returns'), COUNTROWS('Orders'))
```

### Color_Revenue

```dax
IF(
  [Total Revenue] >= [LY Revenue],
  "#aad576",    // xanh
  "#FF0000"     // đỏ
)
```

### Revenue YOY Display

```dax
VAR YoYChange = [Revenue YoY%]
VAR PercentageText = FORMAT(ABS(YoYChange), "0.0%")
RETURN
    IF(
        YoYChange > 0,
        UNICHAR(9650) & " " & PercentageText,  // ▲
        IF(
            YoYChange < 0,
            UNICHAR(9660) & " " & PercentageText,  // ▼
            "-"  // No change
        )
    )
```

### Revenue YoY Color

```dax
SWITCH(
    TRUE(),
    [Revenue YoY%] > 0, "#2ecc71",         -- Xanh lá cây (tăng mạnh)
    [Revenue YoY%] < 0, "#e74c3c",             -- Đỏ (giảm)
    "#808080"                                   -- Màu xám nếu null
)
```

### LY Profit

```dax
CALCULATE(
    [Total Profit],
    SAMEPERIODLASTYEAR( Calendar[Date] )
)
```

### LY Profit Margin

```dax
DIVIDE(
    [LY Profit],
    [LY Revenue],      
    0
)
```

### LY Customers

```dax
CALCULATE(
    [Total Customers],
    SAMEPERIODLASTYEAR( Calendar[Date] )
)
```

### Total Orders

```dax
SUM(Orders[Quantity])
```

### LY Orders

```dax
CALCULATE(
    [Total Orders],
    SAMEPERIODLASTYEAR( Calendar[Date] )
)
```

### Profit YoY%

```dax
VAR Curr = [Total Profit]
VAR Prev = CALCULATE( [Total Profit], SAMEPERIODLASTYEAR( Calendar[Date] ) )
RETURN
    DIVIDE( Curr - Prev, Prev, 0 )
```

### Profit Margin YoY%

```dax
VAR Curr = [Profit Margin]  // đã có measure Profit Margin = Total Profit / Total Revenue
VAR Prev =
    DIVIDE(
        CALCULATE( [Total Profit], SAMEPERIODLASTYEAR( Calendar[Date] ) ),
        CALCULATE( [Total Revenue], SAMEPERIODLASTYEAR( Calendar[Date] ) ),
        0
    )
RETURN
    DIVIDE( Curr - Prev, Prev, 0 )
```

### Customers YoY%

```dax
VAR Curr = [Total Customers]
VAR Prev = CALCULATE( [Total Customers], SAMEPERIODLASTYEAR( Calendar[Date] ) )
RETURN
    DIVIDE( Curr - Prev, Prev, 0 )
```

### Orders YoY%

```dax
VAR Curr = [Total Orders]
VAR Prev = CALCULATE( [Total Orders], SAMEPERIODLASTYEAR( Calendar[Date] ) )
RETURN
    DIVIDE( Curr - Prev, Prev, 0 )
```

### Profit YoY Display

```dax
VAR YoYChange    = [Profit YoY%]
VAR PercentageText = FORMAT( ABS( YoYChange ), "0.0%" )
RETURN
    IF(
        YoYChange > 0,
        UNICHAR(9650) & " " & PercentageText,   // ▲
        IF(
            YoYChange < 0,
            UNICHAR(9660) & " " & PercentageText, // ▼
            "-"                                   // Không đổi
        )
    )
```

### ProfitMargin YoY Display

```dax
VAR YoYChange    = [Profit Margin YoY%]
VAR PercentageText = FORMAT( ABS( YoYChange ), "0.0%" )
RETURN
    IF(
        YoYChange > 0,
        UNICHAR(9650) & " " & PercentageText,
        IF(
            YoYChange < 0,
            UNICHAR(9660) & " " & PercentageText,
            "-"
        )
    )
```

### Customers YoY Display

```dax
VAR YoYChange    = [Customers YoY%]
VAR PercentageText = FORMAT( ABS( YoYChange ), "0.0%" )
RETURN
    IF(
        YoYChange > 0,
        UNICHAR(9650) & " " & PercentageText,
        IF(
            YoYChange < 0,
            UNICHAR(9660) & " " & PercentageText,
            "-"
        )
    )
```

### Orders YoY Display

```dax
VAR YoYChange    = [Orders YoY%]
VAR PercentageText = FORMAT( ABS( YoYChange ), "0.0%" )
RETURN
    IF(
        YoYChange > 0,
        UNICHAR(9650) & " " & PercentageText,
        IF(
            YoYChange < 0,
            UNICHAR(9660) & " " & PercentageText,
            "-"
        )
    )
```

### Color_Orders

```dax
IF(
  [Total Orders] >= [LY Orders],
  "#143601",    // xanh
  "#FF0000"     // đỏ
)
```

## Calendar

### AOV

```dax
DIVIDE(
    [Total Revenue],
    [Total Orders],
    0
)
```

### SelectedMarketInCharge

```dax
SELECTEDVALUE( People[Region], "No selection" )
```

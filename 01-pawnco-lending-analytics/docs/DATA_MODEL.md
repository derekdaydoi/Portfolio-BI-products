# Mô hình dữ liệu

Star schema: 7 dimension, 6 fact. Mọi khóa dim trong fact đều `NOT NULL` + `FOREIGN KEY`.

```mermaid
erDiagram
    dim_date        ||--o{ fact_loan_month        : month_date_key
    dim_customer    ||--o{ fact_loan_month        : customer_key
    dim_branch      ||--o{ fact_loan_month        : branch_key
    dim_channel     ||--o{ fact_loan_month        : channel_key
    dim_product     ||--o{ fact_loan_month        : product_key
    dim_dpd_bucket  ||--o{ fact_loan_month        : dpd_bucket_key

    dim_date        ||--o{ fact_loan              : "disbursed / terminated / write_off"
    dim_customer    ||--o{ fact_loan              : customer_key
    dim_branch      ||--o{ fact_loan              : branch_key
    dim_channel     ||--o{ fact_loan              : channel_key
    dim_product     ||--o{ fact_loan              : product_key

    fact_loan       ||--o{ fact_payment           : loan_id
    dim_date        ||--o{ fact_payment           : txn_date_key
    dim_branch      ||--o{ fact_payment           : branch_key

    dim_date        ||--o{ fact_application       : created_date_key
    dim_branch      ||--o{ fact_application       : branch_key
    dim_channel     ||--o{ fact_application       : channel_key

    dim_agency      ||--o{ fact_collection_action : agency_key
    dim_date        ||--o{ fact_collection_action : action_date_key

    dim_customer    ||--o{ fact_campaign_member   : customer_key
    dim_date        ||--o{ fact_campaign_member   : send_date_key
```

`fact_loan` vừa là fact (số tiền giải ngân, LTV, MOB lần đầu DPD > 30) vừa là bảng gốc cho `loan_id`.
`fact_payment.loan_id` có FOREIGN KEY tới `fact_loan`: không thể có giao dịch của hợp đồng không tồn tại.
Ba khóa ngày của `fact_loan` (giải ngân, tất toán, xóa nợ) cùng trỏ về `dim_date`. Đây là role-playing dimension: một bảng ngày, ba vai.

## Kích thước

| Bảng | Số dòng | Grain |
|---|---:|---|
| `fact_loan_month` | 162.824 | 1 hợp đồng × 1 tháng chốt (01/2025 → 10/2026) |
| `fact_loan` | 28.649 | 1 hợp đồng |
| `fact_payment` | 154.439 | 1 giao dịch thành công |
| `fact_application` | 20.040 | 1 hồ sơ vay |
| `fact_collection_action` | 281.176 | 1 lần tác động thu hồi |
| `fact_campaign_member` | 2.167 | 1 khách × 1 chiến dịch |
| `dim_customer` | 15.781 | 1 khách (kèm dòng "Không rõ") |
| `dim_date` | 2.192 | 1 ngày, 2022 → 2027 (kèm dòng "N/A") |
| `dim_branch` | 55 | 1 chi nhánh |
| `dim_channel` | 12 | 1 kênh, có nhóm kênh |
| `dim_product` | 6 | 1 loại sản phẩm |
| `dim_dpd_bucket` | 5 | 1 nhóm nợ, có cờ PAR30 / NPL |
| `dim_agency` | 3 | 1 agency, kèm mô hình phí |

## Kết nối Power BI

1. Get Data → SQL Server → database `PawnCo`, chế độ Import.
2. Chỉ chọn các bảng trong schema `dw`. Không kéo `clean` hay `raw`.
3. Quan hệ đã có sẵn dưới dạng FOREIGN KEY nên Power BI tự nhận. Kiểm tra lại: một chiều lọc (single), từ dim sang fact.
4. Đánh dấu `dim_date` là Date table (cột `full_date`).
5. Measure dư nợ phải lấy ngày chốt cuối kỳ, không `SUM` qua các tháng.

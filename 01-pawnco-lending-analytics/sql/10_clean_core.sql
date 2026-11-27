/* =====================================================================
   10_clean_core.sql
   Lớp CLEAN cho 3 nguồn lõi:
     clean.loan_tape            : 5 snapshot loan tape, đã ép kiểu
     clean.branch               : danh mục chi nhánh
     clean.collateral_recovery  : thanh lý tài sản sau write-off
   Việc làm: đổi tên cột sang snake_case, TRIM, ép kiểu an toàn bằng TRY_CONVERT
   (lỗi ép kiểu ra NULL thay vì làm hỏng cả lô), chuẩn hóa DPD âm.
   Quyết định chi tiết: docs/DECISIONS.md, mục LT-*.
   ===================================================================== */
USE PawnCo;
GO

/* ---------- 1. clean.loan_tape ---------- */
DROP TABLE IF EXISTS clean.loan_tape;
CREATE TABLE clean.loan_tape (
    snapshot_date          DATE           NOT NULL,  -- ngày chốt dữ liệu (cuối tháng)
    loan_id                VARCHAR(12)    NOT NULL,  -- mã hợp đồng HD-#######
    customer_id            INT            NOT NULL,
    loan_order             SMALLINT       NULL,      -- khoản vay thứ mấy của khách
    province               NVARCHAR(50)   NULL,      -- tỉnh thường trú
    credit_score           DECIMAL(6,3)   NULL,
    risk_codes             NVARCHAR(400)  NULL,      -- chuỗi JSON, ví dụ ["9001","6001"]
    fraud_score            DECIMAL(4,1)   NULL,
    credit_history         NVARCHAR(50)   NULL,
    work_type              VARCHAR(30)    NULL,
    program_code           VARCHAR(20)    NULL,
    cus_source             NVARCHAR(50)   NULL,      -- kênh khách hàng đến
    branch_name            VARCHAR(20)    NOT NULL,
    loan_type              VARCHAR(20)    NOT NULL,
    start_date             DATE           NOT NULL,  -- ngày giải ngân
    end_date               DATE           NULL,      -- ngày đáo hạn theo hợp đồng
    last_end_date          DATE           NULL,
    last_terminated_date   DATE           NULL,
    rate_profile           NVARCHAR(60)   NULL,
    tenor_days             SMALLINT       NULL,
    loan_lifetime_days     INT            NULL,
    residence_type         VARCHAR(5)     NULL,
    collateral_type        VARCHAR(12)    NOT NULL,  -- MOTORBIKE / CAR
    collateral_value       DECIMAL(18,2)  NULL,      -- giá trị định giá tài sản
    max_loan_allowed       DECIMAL(18,2)  NULL,
    amount                 DECIMAL(18,2)  NOT NULL,  -- tiền giải ngân cho khách
    insurance_fee          DECIMAL(18,2)  NULL,
    total_amount           DECIMAL(18,2)  NULL,      -- amount + insurance_fee
    latest_payable_amount  DECIMAL(18,2)  NULL,
    loan_status            VARCHAR(20)    NOT NULL,
    is_fpd                 BIT            NULL,      -- 1 = trễ ngay kỳ trả đầu tiên
    first_repayment_month  CHAR(7)        NULL,      -- yyyy-mm
    flag_reopen            BIT            NULL,
    os                     DECIMAL(18,2)  NULL,      -- dư nợ gốc còn lại tại snapshot
    dpd                    INT            NULL,      -- số ngày quá hạn tại snapshot
    max_dpd                INT            NULL,
    bucket                 VARCHAR(5)     NULL,
    total_periods          SMALLINT       NULL,
    repaid_periods         SMALLINT       NULL,
    termination_type       VARCHAR(20)    NULL,
    customer_type          VARCHAR(12)    NULL,
    terminated_date        DATE           NULL,
    first_terminated_at    DATETIME2(3)   NULL,
    write_off_lv1_date     DATE           NULL,
    write_off_date         DATE           NULL,
    original_balance       DECIMAL(18,2)  NULL,
    CONSTRAINT pk_clean_loan_tape PRIMARY KEY (snapshot_date, loan_id)
);

INSERT INTO clean.loan_tape
SELECT
    TRY_CONVERT(DATE, DATE_KEY, 23),
    TRIM(LOAN_ID),
    TRY_CONVERT(INT, CUSTOMER_ID),
    TRY_CONVERT(SMALLINT, LOAN_ORDER),
    NULLIF(TRIM(C_PERMANENT_PROVINCE), N''),
    TRY_CONVERT(DECIMAL(6,3), K_CREDIT_SCORE),
    NULLIF(TRIM(K_RISKS_CODE), N''),
    TRY_CONVERT(DECIMAL(4,1), K_FRAUD_SCORE),
    NULLIF(TRIM(CREDIT_HISTORY), N''),
    NULLIF(TRIM(C_WORK_TYPE), N''),
    NULLIF(TRIM(BUSINESS_PROGRAM_CODE), N''),
    NULLIF(TRIM(CUS_SOURCE), N''),
    TRIM(BRANCH_NAME),
    TRIM(LOAN_TYPE),
    TRY_CONVERT(DATE, START_DATE, 23),
    TRY_CONVERT(DATE, END_DATE, 23),
    TRY_CONVERT(DATE, LAST_END_DATE, 23),
    TRY_CONVERT(DATE, LAST_TERMINATED_DATE, 23),
    NULLIF(TRIM(RATE_PROFILE_NAME), N''),
    TRY_CONVERT(SMALLINT, TENOR),
    TRY_CONVERT(INT, TRY_CONVERT(DECIMAL(10,1), LOAN_LIFETIME)),
    NULLIF(TRIM(TYPE_OF_RESIDENCE_KT), N''),
    TRIM(COLLATERAL_TYPE),
    TRY_CONVERT(DECIMAL(18,2), CO_VALUATION),
    TRY_CONVERT(DECIMAL(18,2), CO_MAX_LOAN),
    TRY_CONVERT(DECIMAL(18,2), AMOUNT),
    TRY_CONVERT(DECIMAL(18,2), INSURANCE_FEE),
    TRY_CONVERT(DECIMAL(18,2), TOTAL_AMOUNT),
    TRY_CONVERT(DECIMAL(18,2), LATEST_PAYABLE_AMOUNT),
    TRIM(LOAN_STATUS),
    TRY_CONVERT(BIT, IS_FPD),
    NULLIF(TRIM(FIRST_REPAYMENT_PERIOD), N''),
    TRY_CONVERT(BIT, FLAG_REOPEN_ACCOUNT),
    TRY_CONVERT(DECIMAL(18,2), OS),
    CASE WHEN TRY_CONVERT(INT, DPD) < 0 THEN 0 ELSE TRY_CONVERT(INT, DPD) END,   -- LT-01: DPD âm = trả trước hạn, quy về 0
    TRY_CONVERT(INT, TRY_CONVERT(DECIMAL(10,1), MAX_DPD)),
    NULLIF(TRIM(BUCKET), N''),
    TRY_CONVERT(SMALLINT, TRY_CONVERT(DECIMAL(6,1), TOTAL_PERIOD)),
    TRY_CONVERT(SMALLINT, TRY_CONVERT(DECIMAL(6,1), REPAYMENT_PERIOD)),
    NULLIF(TRIM(TERMINATION_TYPE), N''),
    NULLIF(TRIM(CUSTOMER_TYPE), N''),
    TRY_CONVERT(DATE, TERMINATED_DATE, 23),
    TRY_CONVERT(DATETIME2(3), TIME_TERMINATE_FIRST, 121),
    TRY_CONVERT(DATE, WRITE_OFF_LV1_DATE, 23),
    TRY_CONVERT(DATE, WRITE_OFF_DATE, 23),
    TRY_CONVERT(DECIMAL(18,2), ORIGINAL_BALANCE)
FROM raw.loan_tape;
GO

/* ---------- 2. clean.branch ---------- */
DROP TABLE IF EXISTS clean.branch;
CREATE TABLE clean.branch (
    branch_name       VARCHAR(20)  NOT NULL PRIMARY KEY,
    branch_no         SMALLINT     NOT NULL,   -- số thứ tự lấy từ tên "Branch N"
    open_month        DATE         NOT NULL,   -- ngày đầu tháng khai trương
    last_disb_month   DATE         NULL,       -- tháng giải ngân cuối cùng
    close_month       DATE         NULL        -- NULL = vẫn hoạt động
);
INSERT INTO clean.branch
SELECT TRIM(BRANCH_NAME),
       TRY_CONVERT(SMALLINT, REPLACE(BRANCH_NAME, 'Branch ', '')),
       TRY_CONVERT(DATE, OPEN_M + '-01', 23),
       TRY_CONVERT(DATE, LAST_DISB_M + '-01', 23),
       TRY_CONVERT(DATE, NULLIF(CLOSE_M, '') + '-01', 23)
FROM raw.ref_branch_master;
GO

/* ---------- 3. clean.collateral_recovery ---------- */
DROP TABLE IF EXISTS clean.collateral_recovery;
CREATE TABLE clean.collateral_recovery (
    loan_id           VARCHAR(12)    NOT NULL PRIMARY KEY,
    asset_type        VARCHAR(12)    NOT NULL,
    write_off_date    DATE           NULL,
    liquidation_date  DATE           NULL,     -- NULL = chưa bán được tài sản
    sale_value        DECIMAL(18,2)  NULL,
    liquidation_cost  DECIMAL(18,2)  NULL,
    outcome           NVARCHAR(40)   NULL
);
INSERT INTO clean.collateral_recovery
SELECT TRIM(LOAN_ID), TRIM(ASSET),
       TRY_CONVERT(DATE, WRITE_OFF_DATE, 23),
       TRY_CONVERT(DATE, LIQUIDATION_DATE, 23),
       TRY_CONVERT(DECIMAL(18,2), SALE_VALUE),
       TRY_CONVERT(DECIMAL(18,2), LIQUIDATION_COST),
       NULLIF(TRIM(OUTCOME), N'')
FROM raw.ref_collateral_recovery;
GO

/* ---------- 4. Ghi nhật ký chất lượng ---------- */
DECLARE @n INT;
SELECT @n = COUNT(*) FROM raw.loan_tape WHERE TRY_CONVERT(INT, DPD) < 0;
EXEC audit.usp_log_issue 'raw.loan_tape', 'LT-01_NEGATIVE_DPD',
     N'DPD âm (khách trả trước kỳ hạn), hệ thống nguồn ghi số ngày còn lại dưới dạng số âm', @n, 'FIX',
     N'Không sửa: AVG(dpd) và mọi phép so sánh dpd <= k bị kéo lệch';

SELECT @n = COUNT(*) FROM (SELECT loan_id FROM clean.loan_tape GROUP BY loan_id
                           HAVING COUNT(DISTINCT branch_name) > 1 OR COUNT(DISTINCT ISNULL(cus_source, N'?')) > 1) x;
EXEC audit.usp_log_issue 'raw.loan_tape', 'LT-02_ATTR_DRIFT',
     N'Hợp đồng đổi chi nhánh hoặc kênh giữa các kỳ chốt (gồm cả kênh bị trống ở một số kỳ)', @n, 'FLAG',
     N'Khi dựng dim: lấy giá trị KHÁC NULL mới nhất (SCD loại 1). Nếu không, một hợp đồng bị đếm ở 2 chi nhánh hoặc rơi vào Không rõ';

SELECT @n = COUNT(DISTINCT loan_id) FROM clean.loan_tape WHERE cus_source IS NULL;
EXEC audit.usp_log_issue 'raw.loan_tape', 'LT-03_MISSING_CHANNEL',
     N'Hợp đồng không có kênh khách hàng', @n, 'MAP',
     N'Gán vào thành viên "Không rõ" của dim_channel thay vì để NULL, để tổng theo kênh vẫn bằng tổng toàn công ty';

INSERT INTO audit.run_log (step, rows_out) SELECT '10_clean_core', COUNT(*) FROM clean.loan_tape;
GO

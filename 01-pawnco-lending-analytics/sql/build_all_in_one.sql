/* =====================================================================
   build_all_in_one.sql   Toàn bộ warehouse trong MỘT file: mở trong SSMS, bấm F5. Không cần SQLCMD Mode.
   Nội dung = ghép nguyên văn các file 00 → 40 (gồm 35) theo thứ tự. Muốn đọc từng phần thì mở file lẻ.
   Kết quả đúng: bảng cuối cùng có 26 dòng, cột passed đều = 1.
   ===================================================================== */

/* ######################## 00_schemas.sql ######################## */
/* =====================================================================
   00_schemas.sql
   Tạo 3 schema của warehouse, tách hẳn khỏi raw:
     clean : dữ liệu đã làm sạch, đúng kiểu, đúng khóa (1 nguồn = 1 bảng)
     dw    : mô hình star cho báo cáo (dim_*, fact_*)
     audit : nhật ký chất lượng, dòng bị cách ly, nhật ký chạy
   Idempotent: chạy lại bao nhiêu lần cũng cho cùng kết quả.
   ===================================================================== */
USE PawnCo;
GO
IF SCHEMA_ID(N'clean') IS NULL EXEC (N'CREATE SCHEMA clean');
IF SCHEMA_ID(N'dw')    IS NULL EXEC (N'CREATE SCHEMA dw');
IF SCHEMA_ID(N'audit') IS NULL EXEC (N'CREATE SCHEMA audit');
GO

/* Nhật ký chất lượng: mỗi quy tắc làm sạch = 1 dòng, có số dòng bị ảnh hưởng */
IF OBJECT_ID(N'audit.dq_issue') IS NULL
CREATE TABLE audit.dq_issue (
    issue_id       INT IDENTITY(1,1) CONSTRAINT pk_dq_issue PRIMARY KEY,
    source_table   SYSNAME        NOT NULL,
    rule_code      VARCHAR(40)    NOT NULL,
    description    NVARCHAR(300)  NOT NULL,
    rows_affected  INT            NOT NULL,
    action_taken   VARCHAR(12)    NOT NULL
        CONSTRAINT ck_dq_issue_action CHECK (action_taken IN ('FIX', 'DEDUP', 'QUARANTINE', 'FLAG', 'MAP')),
    kpi_impact     NVARCHAR(300)  NULL,
    logged_at      DATETIME2(0)   NOT NULL CONSTRAINT df_dq_issue_at DEFAULT SYSDATETIME(),
    CONSTRAINT uq_dq_issue UNIQUE (source_table, rule_code)
);
GO

/* Kho cách ly chung: giữ nguyên dòng gốc dạng JSON để truy vết, không xóa mất */
IF OBJECT_ID(N'audit.quarantine') IS NULL
CREATE TABLE audit.quarantine (
    quarantine_id  BIGINT IDENTITY(1,1) CONSTRAINT pk_quarantine PRIMARY KEY,
    source_table   SYSNAME        NOT NULL,
    source_key     NVARCHAR(100)  NULL,
    reason         VARCHAR(40)    NOT NULL,
    payload        NVARCHAR(MAX)  NOT NULL CONSTRAINT ck_quarantine_json CHECK (ISJSON(payload) = 1),
    logged_at      DATETIME2(0)   NOT NULL CONSTRAINT df_quarantine_at DEFAULT SYSDATETIME()
);
GO

/* Nhật ký chạy từng bước */
IF OBJECT_ID(N'audit.run_log') IS NULL
CREATE TABLE audit.run_log (
    run_id        INT IDENTITY(1,1) CONSTRAINT pk_run_log PRIMARY KEY,
    step          VARCHAR(60)   NOT NULL,
    rows_out      INT           NULL,
    finished_at   DATETIME2(0)  NOT NULL CONSTRAINT df_run_log_at DEFAULT SYSDATETIME()
);
GO

/* Ghi (hoặc ghi đè) một quy tắc vào nhật ký. MERGE theo (bảng, mã quy tắc) để chạy lại không nhân dòng. */
CREATE OR ALTER PROCEDURE audit.usp_log_issue
    @source_table SYSNAME, @rule_code VARCHAR(40), @description NVARCHAR(300),
    @rows_affected INT, @action_taken VARCHAR(12), @kpi_impact NVARCHAR(300) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    MERGE audit.dq_issue AS t
    USING (SELECT @source_table AS source_table, @rule_code AS rule_code) AS s
       ON t.source_table = s.source_table AND t.rule_code = s.rule_code
    WHEN MATCHED THEN UPDATE SET description = @description, rows_affected = @rows_affected,
                                 action_taken = @action_taken, kpi_impact = @kpi_impact, logged_at = SYSDATETIME()
    WHEN NOT MATCHED THEN INSERT (source_table, rule_code, description, rows_affected, action_taken, kpi_impact)
                          VALUES (@source_table, @rule_code, @description, @rows_affected, @action_taken, @kpi_impact);
END;
GO

GO

/* ######################## 10_clean_core.sql ######################## */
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

GO

/* ######################## 11_clean_payment.sql ######################## */
/* =====================================================================
   11_clean_payment.sql   nguồn: raw.payments (157.339 dòng)
   Grain đích: 1 dòng = 1 giao dịch thành công, khóa txn_id.
   Nguyên tắc: MỖI dòng raw đi đúng một nơi, hoặc clean.payment hoặc
   audit.quarantine. Kiểm tra cuối file chứng minh: raw = clean + cách ly.
   Quyết định chi tiết: docs/DECISIONS.md, mục PAY-*.
   ===================================================================== */
USE PawnCo;
GO
DROP TABLE IF EXISTS clean.payment;
CREATE TABLE clean.payment (
    txn_id        VARCHAR(12)    NOT NULL CONSTRAINT pk_clean_payment PRIMARY KEY,
    loan_id       VARCHAR(12)    NOT NULL,
    txn_time      DATETIME2(0)   NOT NULL,
    txn_date      AS CAST(txn_time AS DATE) PERSISTED,
    pay_channel   VARCHAR(20)    NOT NULL,
    txn_type      VARCHAR(10)    NOT NULL CONSTRAINT ck_clean_payment_type CHECK (txn_type IN ('PAYMENT', 'REVERSAL')),
    amount        DECIMAL(18,2)  NOT NULL,
    principal     DECIMAL(18,2)  NOT NULL,
    fee_interest  DECIMAL(18,2)  NOT NULL,
    ref_txn_id    VARCHAR(12)    NULL,          -- giao dịch REVERSAL trỏ về giao dịch gốc
    is_reversed   BIT            NOT NULL CONSTRAINT df_clean_payment_rev DEFAULT 0,
    CONSTRAINT ck_clean_payment_split CHECK (amount = principal + fee_interest)
);
DELETE FROM audit.quarantine WHERE source_table = 'raw.payments';
GO

/* Một câu duy nhất phân loại toàn bộ raw: mỗi bước một CTE, đọc từ trên xuống như một quy trình. */
WITH b1_typed AS (                         -- ép kiểu + chuẩn hóa định dạng
    SELECT p.*,
           UPPER(TRIM(p.LOAN_ID))                                              AS loan_id_c,
           CASE WHEN p.PAY_CHANNEL = 'E_WALLET'                                -- PAY-02: nguồn ví điện tử ghi dd/mm/yyyy
                THEN TRY_CONVERT(DATETIME2(0), p.TXN_TIME, 103)
                ELSE TRY_CONVERT(DATETIME2(0), p.TXN_TIME, 120) END            AS txn_time_c,
           TRY_CONVERT(DECIMAL(18,2), REPLACE(REPLACE(p.AMOUNT, '.', ''), ',', '')) AS amount_c,   -- PAY-03
           TRY_CONVERT(DECIMAL(18,2), p.PRINCIPAL_PART)                        AS principal_c,
           TRY_CONVERT(DECIMAL(18,2), p.FEE_INTEREST_PART)                     AS fee_c
    FROM raw.payments AS p
),
b2_ranked AS (                             -- đánh số bản sao theo mã giao dịch
    SELECT *, ROW_NUMBER() OVER (PARTITION BY TRIM(TXN_ID) ORDER BY txn_time_c) AS dup_rank
    FROM b1_typed
),
b3_classified AS (                         -- lý do loại; thứ tự CASE = thứ tự ưu tiên, kiểm tra rẻ đặt trước
    SELECT *,
           CASE WHEN dup_rank > 1                               THEN 'DUPLICATE'
                WHEN UPPER(TRIM(STATUS)) <> 'SUCCESS'           THEN 'FAILED'
                WHEN txn_time_c IS NULL OR amount_c IS NULL     THEN 'UNPARSEABLE'
                WHEN NOT EXISTS (SELECT 1 FROM clean.loan_tape t WHERE t.loan_id = b2_ranked.loan_id_c)
                                                                THEN 'ORPHAN_LOAN'
                WHEN amount_c <> principal_c + fee_c            THEN 'SPLIT_MISMATCH'
           END AS reject_reason
    FROM b2_ranked
)
SELECT * INTO #classified FROM b3_classified;

INSERT INTO clean.payment (txn_id, loan_id, txn_time, pay_channel, txn_type, amount, principal, fee_interest, ref_txn_id)
SELECT TRIM(TXN_ID), loan_id_c, txn_time_c, UPPER(TRIM(PAY_CHANNEL)), UPPER(TRIM(TXN_TYPE)),
       amount_c, principal_c, fee_c, NULLIF(TRIM(REF_TXN_ID), '')
FROM #classified
WHERE reject_reason IS NULL;

/* Cách ly: lưu nguyên dòng raw dạng JSON, để ai cũng truy vết được vì sao dòng này không vào báo cáo */
INSERT INTO audit.quarantine (source_table, source_key, reason, payload)
SELECT 'raw.payments', TRIM(c.TXN_ID), c.reject_reason,
       (SELECT c.TXN_ID, c.LOAN_ID, c.TXN_TIME, c.PAY_CHANNEL, c.TXN_TYPE, c.AMOUNT,
               c.PRINCIPAL_PART, c.FEE_INTEREST_PART, c.REF_TXN_ID, c.STATUS
        FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES)
FROM #classified AS c
WHERE c.reject_reason IS NOT NULL;

/* PAY-06: đánh dấu giao dịch gốc đã bị đảo. Giữ cả hai dòng: tổng tự triệt tiêu, lịch sử còn nguyên. */
UPDATE p SET is_reversed = 1
FROM clean.payment AS p
WHERE EXISTS (SELECT 1 FROM clean.payment r WHERE r.txn_type = 'REVERSAL' AND r.ref_txn_id = p.txn_id);

CREATE INDEX ix_clean_payment_loan ON clean.payment (loan_id, txn_date) INCLUDE (amount, principal, txn_type);
GO

/* Ghi nhật ký chất lượng */
DECLARE @n INT;
SELECT @n = COUNT(*) FROM audit.quarantine WHERE source_table = 'raw.payments' AND reason = 'DUPLICATE';
EXEC audit.usp_log_issue 'raw.payments', 'PAY-01_DUPLICATE', N'Cùng TXN_ID xuất hiện nhiều lần do cổng thanh toán retry', @n, 'DEDUP',
     N'Tiền thu bị thổi phồng, đối soát với mức giảm dư nợ lệch';
SELECT @n = COUNT(*) FROM raw.payments WHERE PAY_CHANNEL = 'E_WALLET';
EXEC audit.usp_log_issue 'raw.payments', 'PAY-02_DATE_FORMAT', N'Nguồn ví điện tử ghi thời gian dd/mm/yyyy, các nguồn khác yyyy-mm-dd', @n, 'FIX',
     N'Ép kiểu một kiểu cho tất cả sẽ đảo ngày/tháng hoặc ra NULL với ngày > 12';
SELECT @n = COUNT(*) FROM raw.payments WHERE AMOUNT LIKE '%[.,]%';
EXEC audit.usp_log_issue 'raw.payments', 'PAY-03_AMOUNT_TEXT', N'Số tiền dạng chữ có dấu phân cách nghìn', @n, 'FIX',
     N'TRY_CONVERT trực tiếp ra NULL, giao dịch biến mất khỏi tổng';
SELECT @n = COUNT(*) FROM audit.quarantine WHERE source_table = 'raw.payments' AND reason = 'FAILED';
EXEC audit.usp_log_issue 'raw.payments', 'PAY-04_FAILED', N'Giao dịch thất bại vẫn nằm trong file', @n, 'QUARANTINE',
     N'Tính cả tiền chưa từng vào tài khoản';
SELECT @n = COUNT(*) FROM audit.quarantine WHERE source_table = 'raw.payments' AND reason = 'ORPHAN_LOAN';
EXEC audit.usp_log_issue 'raw.payments', 'PAY-05_ORPHAN', N'Mã hợp đồng không tồn tại (dạng HD-9xxxxxx, số tiền 1.000–10.000đ): giao dịch test của IT', @n, 'QUARANTINE',
     N'Không gắn được chi nhánh/kênh, làm lệch tổng theo chiều';
SELECT @n = COUNT(*) FROM clean.payment WHERE is_reversed = 1;
EXEC audit.usp_log_issue 'raw.payments', 'PAY-06_REVERSAL', N'Giao dịch ghi nhầm được đảo bằng một giao dịch âm', @n, 'FLAG',
     N'Xóa cặp giao dịch thì mất dấu vết kiểm toán; giữ cả hai và gắn cờ is_reversed';

INSERT INTO audit.run_log (step, rows_out) SELECT '11_clean_payment', COUNT(*) FROM clean.payment;

/* Kiểm tra bảo toàn dòng: raw = clean + cách ly */
SELECT (SELECT COUNT(*) FROM raw.payments)                                                    AS raw_rows,
       (SELECT COUNT(*) FROM clean.payment)                                                   AS clean_rows,
       (SELECT COUNT(*) FROM audit.quarantine WHERE source_table = 'raw.payments')            AS quarantined;
GO

GO

/* ######################## 12_clean_application.sql ######################## */
/* =====================================================================
   12_clean_application.sql   nguồn: raw.applications (hồ sơ vay từ LOS)
   Grain đích: 1 dòng = 1 hồ sơ, khóa app_id. Quyết định: DECISIONS.md, APP-*.
   ===================================================================== */
USE PawnCo;
GO
DROP TABLE IF EXISTS clean.application;
CREATE TABLE clean.application (
    app_id            VARCHAR(12)    NOT NULL CONSTRAINT pk_clean_application PRIMARY KEY,
    created_at        DATETIME2(0)   NOT NULL,
    created_date      AS CAST(created_at AS DATE) PERSISTED,
    submit_device     VARCHAR(10)    NOT NULL,
    customer_id       INT            NOT NULL,
    branch_name       VARCHAR(20)    NOT NULL,
    channel           NVARCHAR(50)   NULL,
    asset_type        VARCHAR(12)    NOT NULL,
    requested_amount  DECIMAL(18,2)  NOT NULL,
    appraised_value   DECIMAL(18,2)  NULL,
    decision          VARCHAR(10)    NOT NULL CONSTRAINT ck_clean_app_decision CHECK (decision IN ('APPROVED', 'REJECTED', 'CANCELLED')),
    reject_reason     NVARCHAR(50)   NULL,
    loan_id           VARCHAR(12)    NULL
);
GO
/* Kênh trong LOS viết nhiều kiểu ("CH-Khách cá nhân", "CH - KHÁCH CÁ NHÂN").
   Chuẩn hóa bằng một khóa so khớp: bỏ khoảng trắng + viết hoa, rồi tra về tên chuẩn lấy từ loan tape. */
WITH channel_ref AS (
    SELECT DISTINCT cus_source AS channel, UPPER(REPLACE(cus_source, ' ', '')) AS match_key
    FROM clean.loan_tape WHERE cus_source IS NOT NULL
),
typed AS (
    SELECT TRIM(APP_ID) AS app_id,
           CASE WHEN UPPER(TRIM(SUBMIT_DEVICE)) = 'TABLET'                  -- APP-02: máy tính bảng ở chi nhánh nhập dd/mm/yyyy
                THEN TRY_CONVERT(DATETIME2(0), CREATED_AT, 103)
                ELSE TRY_CONVERT(DATETIME2(0), CREATED_AT, 120) END AS created_at,
           UPPER(TRIM(SUBMIT_DEVICE)) AS submit_device,
           TRY_CONVERT(INT, CUSTOMER_ID) AS customer_id,
           'Branch ' + CAST(TRY_CONVERT(INT, REPLACE(UPPER(TRIM(BRANCH)), 'BRANCH', '')) AS VARCHAR(5)) AS branch_name,   -- APP-03
           UPPER(REPLACE(TRIM(CHANNEL), ' ', '')) AS channel_key,
           UPPER(TRIM(ASSET_TYPE)) AS asset_type,
           TRY_CONVERT(DECIMAL(18,2), REPLACE(REPLACE(REQUESTED_AMOUNT, '.', ''), ',', '')) AS requested_amount,
           TRY_CONVERT(DECIMAL(18,2), APPRAISED_VALUE) AS appraised_value,
           UPPER(TRIM(DECISION)) AS decision,
           NULLIF(TRIM(REJECT_REASON), N'') AS reject_reason,
           NULLIF(TRIM(LOAN_ID), '') AS loan_id,
           ROW_NUMBER() OVER (PARTITION BY TRIM(APP_ID) ORDER BY (SELECT NULL)) AS dup_rank
    FROM raw.applications
)
INSERT INTO clean.application (app_id, created_at, submit_device, customer_id, branch_name, channel, asset_type,
                               requested_amount, appraised_value, decision, reject_reason, loan_id)
SELECT t.app_id, t.created_at, t.submit_device, t.customer_id, t.branch_name, c.channel, t.asset_type,
       t.requested_amount, t.appraised_value, t.decision, t.reject_reason, t.loan_id
FROM typed AS t
LEFT JOIN channel_ref AS c ON c.match_key = t.channel_key COLLATE Latin1_General_100_BIN2
WHERE t.dup_rank = 1;

CREATE INDEX ix_clean_application_date ON clean.application (created_date) INCLUDE (decision, branch_name, requested_amount);
GO
DECLARE @n INT;
SELECT @n = (SELECT COUNT(*) FROM raw.applications) - (SELECT COUNT(*) FROM clean.application);
EXEC audit.usp_log_issue 'raw.applications', 'APP-01_DUPLICATE', N'Hồ sơ trùng nguyên dòng do lỗi export của LOS', @n, 'DEDUP',
     N'Thổi phồng số hồ sơ, làm lệch tỷ lệ duyệt';
SELECT @n = COUNT(*) FROM raw.applications WHERE UPPER(TRIM(SUBMIT_DEVICE)) = 'TABLET';
EXEC audit.usp_log_issue 'raw.applications', 'APP-02_DATE_BY_DEVICE', N'Định dạng ngày phụ thuộc thiết bị: TABLET nhập dd/mm/yyyy', @n, 'FIX',
     N'Đọc sai ngày/tháng, hồ sơ nhảy sang tháng khác, phễu duyệt theo tháng sai';
SELECT @n = COUNT(*) FROM raw.applications WHERE TRIM(BRANCH) NOT LIKE 'Branch [1-9]%' COLLATE Latin1_General_100_BIN2 OR BRANCH LIKE 'Branch 0%' OR BRANCH <> TRIM(BRANCH);
EXEC audit.usp_log_issue 'raw.applications', 'APP-03_BRANCH_FORMAT', N'Tên chi nhánh nhiều kiểu: "branch 7", "Branch 07", "BRANCH 7 "', @n, 'FIX',
     N'GROUP BY chi nhánh tách 1 chi nhánh thành nhiều dòng; JOIN dim_branch rơi dòng';
SELECT @n = COUNT(*) FROM raw.applications a
WHERE TRIM(a.CHANNEL) <> '' AND NOT EXISTS (SELECT 1 FROM clean.loan_tape t WHERE t.cus_source = TRIM(a.CHANNEL) COLLATE Latin1_General_100_BIN2);
EXEC audit.usp_log_issue 'raw.applications', 'APP-04_CHANNEL_FORMAT', N'Tên kênh viết hoa toàn bộ hoặc mất dấu cách quanh gạch ngang', @n, 'MAP',
     N'Phễu theo kênh bị tách nhỏ, không nối được với kênh của hợp đồng';
INSERT INTO audit.run_log (step, rows_out) SELECT '12_clean_application', COUNT(*) FROM clean.application;
GO

GO

/* ######################## 13_clean_collection.sql ######################## */
/* =====================================================================
   13_clean_collection.sql   nguồn: 3 file log của 3 agency thu hồi nợ
   Ba agency, ba định dạng, ba ngôn ngữ mã kết quả. Hợp nhất về một grain:
   1 dòng = 1 lần tác động (agency, hợp đồng, ngày, kênh, kết quả).
   Quyết định: DECISIONS.md, COL-*.
   ===================================================================== */
USE PawnCo;
GO
/* Bảng ánh xạ mã. PRIMARY KEY là bắt buộc: collation không phân biệt hoa thường coi 'CALL' = 'Call',
   thiếu khóa thì một mã thừa nhân đôi số tác động khi JOIN (fan-out) mà không báo lỗi. */
DROP TABLE IF EXISTS clean.map_collection_code;
CREATE TABLE clean.map_collection_code (
    code_type    VARCHAR(10)   NOT NULL,
    source_value NVARCHAR(40)  NOT NULL,
    std_value    VARCHAR(12)   NOT NULL,
    CONSTRAINT pk_map_collection_code PRIMARY KEY (code_type, source_value));
INSERT INTO clean.map_collection_code VALUES
 ('CHANNEL', N'CALL', 'CALL'), ('CHANNEL', N'SMS', 'SMS'), ('CHANNEL', N'FIELD', 'FIELD'),
 ('CHANNEL', N'Gọi điện', 'CALL'), ('CHANNEL', N'Tin nhắn', 'SMS'), ('CHANNEL', N'Đi thực địa', 'FIELD'), ('CHANNEL', N'Visit', 'FIELD'),
 ('RESULT', N'NO_ANSWER', 'NO_ANSWER'), ('RESULT', N'RPC', 'RPC'), ('RESULT', N'PTP', 'PTP'), ('RESULT', N'REFUSE', 'REFUSE'),
 ('RESULT', N'PAID', 'PAID'), ('RESULT', N'SENT', 'SENT'),
 ('RESULT', N'Không nghe máy', 'NO_ANSWER'), ('RESULT', N'Gặp đúng người', 'RPC'), ('RESULT', N'Hứa trả', 'PTP'),
 ('RESULT', N'Từ chối trả', 'REFUSE'), ('RESULT', N'Đã thanh toán', 'PAID'), ('RESULT', N'Đã gửi', 'SENT'),
 ('RESULT', N'No answer', 'NO_ANSWER'), ('RESULT', N'Right party contact', 'RPC'), ('RESULT', N'Promise to pay', 'PTP'),
 ('RESULT', N'Refused to pay', 'REFUSE'), ('RESULT', N'Delivered', 'SENT');

DROP TABLE IF EXISTS clean.collection_action;
CREATE TABLE clean.collection_action (
    action_id     INT IDENTITY(1,1) CONSTRAINT pk_clean_collection_action PRIMARY KEY,
    agency        CHAR(1)        NOT NULL,
    loan_id       VARCHAR(12)    NOT NULL,
    action_date   DATE           NOT NULL,
    channel       VARCHAR(10)    NOT NULL,
    result        VARCHAR(12)    NOT NULL,
    ptp_amount    DECIMAL(18,2)  NULL,
    agent_id      VARCHAR(10)    NULL,
    is_after_paid BIT            NOT NULL CONSTRAINT df_clean_col_after_paid DEFAULT 0
);
DELETE FROM audit.quarantine WHERE source_table = 'raw.collection_*';
GO
WITH unified AS (
    SELECT 'A' AS agency, TRIM(loan_id) AS loan_id, TRY_CONVERT(DATE, action_date, 23) AS action_date,
           action_type AS ch, result_code AS res, TRY_CONVERT(DECIMAL(18,2), ptp_amount) AS ptp_amount, agent_id
    FROM raw.collection_agency_a
    UNION ALL
    SELECT DISTINCT 'B', TRIM(ma_hop_dong), TRY_CONVERT(DATE, ngay_tac_dong, 103), hinh_thuc, ket_qua,   -- COL-01: file tháng chồng lấn
           TRY_CONVERT(DECIMAL(18,2), REPLACE(so_tien_hua_tra, '.', '')), nhan_vien
    FROM raw.collection_agency_b
    UNION ALL
    SELECT 'C', TRIM(CONTRACT_NO), CAST(TRY_CONVERT(DATETIME2(0), ACT_TIME, 126) AS DATE), CHANNEL, OUTCOME,
           TRY_CONVERT(DECIMAL(18,2), PROMISED_AMT), COLLECTOR
    FROM raw.collection_agency_c
),
mapped AS (                       -- LEFT JOIN để mã lạ KHÔNG biến mất im lặng: nó đi vào cách ly
    SELECT u.*, mc.std_value AS channel_std, mr.std_value AS result_std
    FROM unified u
    LEFT JOIN clean.map_collection_code mc ON mc.code_type = 'CHANNEL' AND mc.source_value = u.ch
    LEFT JOIN clean.map_collection_code mr ON mr.code_type = 'RESULT'  AND mr.source_value = u.res
)
SELECT * INTO #mapped FROM mapped;

INSERT INTO clean.collection_action (agency, loan_id, action_date, channel, result, ptp_amount, agent_id)
SELECT agency, loan_id, action_date, channel_std, result_std, ptp_amount, agent_id
FROM #mapped WHERE channel_std IS NOT NULL AND result_std IS NOT NULL AND action_date IS NOT NULL;

INSERT INTO audit.quarantine (source_table, source_key, reason, payload)
SELECT 'raw.collection_*', m.loan_id, 'UNMAPPED_CODE',
       (SELECT m.agency, m.loan_id, m.action_date, m.ch, m.res FOR JSON PATH, WITHOUT_ARRAY_WRAPPER, INCLUDE_NULL_VALUES)
FROM #mapped m WHERE m.channel_std IS NULL OR m.result_std IS NULL OR m.action_date IS NULL;

/* COL-03: tác động trong 30 ngày sau khi khách đã trả. Không xóa (việc thật đã xảy ra), chỉ gắn cờ
   để tính phí agency và hiệu quả cho đúng. */
UPDATE x SET is_after_paid = 1
FROM clean.collection_action AS x
WHERE EXISTS (SELECT 1 FROM clean.collection_action p
              WHERE p.result = 'PAID' AND p.agency = x.agency AND p.loan_id = x.loan_id
                AND x.action_date > p.action_date AND x.action_date <= DATEADD(DAY, 30, p.action_date));

CREATE INDEX ix_clean_collection_loan ON clean.collection_action (loan_id, agency, action_date) INCLUDE (result);
GO
DECLARE @n INT;
SELECT @n = (SELECT COUNT(*) FROM raw.collection_agency_b) - (SELECT COUNT(*) FROM clean.collection_action WHERE agency = 'B');
EXEC audit.usp_log_issue 'raw.collection_agency_b', 'COL-01_DUPLICATE', N'File tháng của agency B chồng lấn nhau, dòng trùng nguyên vẹn', @n, 'DEDUP',
     N'Thổi phồng cường độ tác động của B';
SELECT @n = (SELECT COUNT(*) FROM raw.collection_agency_b) + (SELECT COUNT(*) FROM raw.collection_agency_c);
EXEC audit.usp_log_issue 'raw.collection_*', 'COL-02_CODE_LANGUAGE', N'Ba agency dùng ba bộ mã kết quả (Anh, Việt, mã viết tắt) và ba định dạng ngày', @n, 'MAP',
     N'Không so sánh được hiệu quả giữa các agency';
SELECT @n = COUNT(*) FROM clean.collection_action WHERE is_after_paid = 1;
EXEC audit.usp_log_issue 'raw.collection_*', 'COL-03_AFTER_PAID', N'Tác động phát sinh sau khi khách đã thanh toán (trong 30 ngày)', @n, 'FLAG',
     N'Phí trả cho agency tính theo số lần tác động bị đội lên';
SELECT @n = COUNT(*) FROM audit.quarantine WHERE source_table = 'raw.collection_*';
EXEC audit.usp_log_issue 'raw.collection_*', 'COL-04_UNMAPPED', N'Mã kênh/kết quả không có trong bảng ánh xạ, hoặc ngày không đọc được', @n, 'QUARANTINE',
     N'INNER JOIN sẽ làm mất dòng im lặng; LEFT JOIN + cách ly giúp phát hiện mã mới khi agency đổi hệ thống';
INSERT INTO audit.run_log (step, rows_out) SELECT '13_clean_collection', COUNT(*) FROM clean.collection_action;
GO

GO

/* ######################## 14_clean_loan_month.sql ######################## */
/* =====================================================================
   14_clean_loan_month.sql   nguồn: raw.snapshots_legacy (hệ thống cũ) + clean.loan_tape (hệ thống mới)
   Grain đích: 1 dòng = 1 hợp đồng chưa tất toán × 1 tháng chốt, 01/2025 → 10/2026 (22 tháng).
   Ghép hai hệ thống là phần dễ sai nhất của cả dự án. Quyết định: DECISIONS.md, LM-*.
   ===================================================================== */
USE PawnCo;
GO
DROP TABLE IF EXISTS clean.loan_month;
CREATE TABLE clean.loan_month (
    month_end     DATE           NOT NULL,
    loan_id       VARCHAR(12)    NOT NULL,
    os            DECIMAL(18,2)  NOT NULL,
    dpd           INT            NOT NULL CONSTRAINT ck_clean_lm_dpd CHECK (dpd >= 0),
    status_group  VARCHAR(6)     NOT NULL CONSTRAINT ck_clean_lm_status CHECK (status_group IN ('ACTIVE', 'WO1', 'WO')),
    source        VARCHAR(10)    NOT NULL,
    CONSTRAINT pk_clean_loan_month PRIMARY KEY (month_end, loan_id)
);
GO
/* LM-01: tháng chồng lấn 06/2026 trở đi lấy hệ thống mới, trước đó lấy hệ thống cũ.
   LM-02: hệ thống cũ đếm DPD lớn hơn 1 ngày (tính cả ngày đến hạn) -> trừ 1.
   LM-03: chi nhánh KHÔNG lấy từ mã chi nhánh của legacy (thiếu mã PGD047 trong bảng ánh xạ),
          mà để dim_branch gắn theo thuộc tính của hợp đồng. Vì vậy bảng này không có cột chi nhánh. */
WITH legacy AS (
    SELECT TRY_CONVERT(DATE, l.SNAP_DATE, 103)                                    AS month_end,
           TRIM(l.CONTRACT_NO)                                                    AS loan_id,
           TRY_CONVERT(DECIMAL(18,2), l.PRIN_OS)                                  AS os,
           CASE WHEN TRY_CONVERT(INT, l.DPD_DAYS) > 0 THEN TRY_CONVERT(INT, l.DPD_DAYS) - 1 ELSE 0 END AS dpd,
           CASE l.STAT WHEN 'A' THEN 'ACTIVE' WHEN 'W1' THEN 'WO1' WHEN 'W' THEN 'WO' END AS status_group
    FROM raw.snapshots_legacy AS l
    WHERE TRY_CONVERT(DATE, l.SNAP_DATE, 103) < '2026-06-30'
      AND EXISTS (SELECT 1 FROM clean.loan_tape t WHERE t.loan_id = TRIM(l.CONTRACT_NO))
)
INSERT INTO clean.loan_month (month_end, loan_id, os, dpd, status_group, source)
SELECT month_end, loan_id, os, dpd, status_group, 'LEGACY' FROM legacy
UNION ALL
SELECT snapshot_date, loan_id, os, dpd,
       CASE WHEN loan_status IN ('Disbursed', 'Pending_terminated') THEN 'ACTIVE'
            WHEN loan_status = 'Write_off_lv1' THEN 'WO1' ELSE 'WO' END,
       'NEW'
FROM clean.loan_tape
WHERE loan_status <> 'Terminated';
GO
DECLARE @n INT;
SELECT @n = COUNT(*) FROM raw.snapshots_legacy WHERE TRY_CONVERT(DATE, SNAP_DATE, 103) >= '2026-06-30';
EXEC audit.usp_log_issue 'raw.snapshots_legacy', 'LM-01_OVERLAP', N'Hai hệ thống cùng có dữ liệu tháng 06/2026 trở đi', @n, 'DEDUP',
     N'Lấy cả hai thì dư nợ các tháng chồng lấn gấp đôi; quy tắc: hệ thống mới thắng';
SELECT @n = COUNT(*) FROM raw.snapshots_legacy WHERE TRY_CONVERT(INT, DPD_DAYS) > 0;
EXEC audit.usp_log_issue 'raw.snapshots_legacy', 'LM-02_DPD_CONVENTION', N'Hệ thống cũ đếm DPD lớn hơn hệ thống mới 1 ngày (đối chiếu trên tháng chồng lấn)', @n, 'FIX',
     N'Bước nhảy giả ở PAR30 và vintage đúng tháng chuyển hệ thống';
SELECT @n = COUNT(*) FROM raw.snapshots_legacy l WHERE NOT EXISTS (SELECT 1 FROM raw.ref_branch_code_map m WHERE m.BR_CODE = l.BR_CODE);
EXEC audit.usp_log_issue 'raw.snapshots_legacy', 'LM-03_UNMAPPED_BRANCH', N'Mã chi nhánh PGD047 không có trong bảng ánh xạ', @n, 'MAP',
     N'INNER JOIN làm mất dư nợ của cả một chi nhánh mà không báo lỗi; chi nhánh lấy theo hợp đồng thay vì theo mã';
INSERT INTO audit.run_log (step, rows_out) SELECT '14_clean_loan_month', COUNT(*) FROM clean.loan_month;
GO

GO

/* ######################## 15_clean_campaign.sql ######################## */
/* =====================================================================
   15_clean_campaign.sql   nguồn: raw.campaign_reborrow (thí nghiệm SMS mời vay lại, CRM xuất)
   Grain đích: 1 dòng = 1 khách × 1 chiến dịch. Quyết định: DECISIONS.md, CMP-*.
   ===================================================================== */
USE PawnCo;
GO
DROP TABLE IF EXISTS clean.campaign_member;
CREATE TABLE clean.campaign_member (
    campaign_id    VARCHAR(20)  NOT NULL,
    customer_id    INT          NOT NULL,
    wave           CHAR(7)      NOT NULL,
    send_date      DATE         NOT NULL,
    grp            CHAR(1)      NOT NULL CONSTRAINT ck_clean_cmp_grp CHECK (grp IN ('T', 'C')),
    sms_delivered  BIT          NOT NULL,
    is_contaminated AS CAST(CASE WHEN grp = 'C' AND sms_delivered = 1 THEN 1 ELSE 0 END AS BIT) PERSISTED,
    CONSTRAINT pk_clean_campaign_member PRIMARY KEY (campaign_id, customer_id)
);
INSERT INTO clean.campaign_member (campaign_id, customer_id, wave, send_date, grp, sms_delivered)
SELECT DISTINCT TRIM(CAMPAIGN_ID), TRY_CONVERT(INT, CUSTOMER_ID), TRIM(WAVE), TRY_CONVERT(DATE, SEND_DATE, 23),
       CASE WHEN UPPER(LEFT(TRIM(GROUP_LABEL), 1)) = 'T' THEN 'T' ELSE 'C' END,      -- CMP-02: 6 kiểu nhãn về T/C
       TRY_CONVERT(BIT, SMS_DELIVERED)
FROM raw.campaign_reborrow;
GO
DECLARE @n INT;
SELECT @n = (SELECT COUNT(*) FROM raw.campaign_reborrow) - (SELECT COUNT(*) FROM clean.campaign_member);
EXEC audit.usp_log_issue 'raw.campaign_reborrow', 'CMP-01_DUPLICATE', N'Khách bị xuất hai lần trong file CRM', @n, 'DEDUP',
     N'Đếm trùng mẫu số, tỷ lệ chuyển đổi sai';
SELECT @n = COUNT(*) FROM raw.campaign_reborrow WHERE GROUP_LABEL COLLATE Latin1_General_100_BIN2 NOT IN ('T', 'C');
EXEC audit.usp_log_issue 'raw.campaign_reborrow', 'CMP-02_GROUP_LABEL', N'Nhãn nhóm có 6 kiểu viết (TREATMENT, Treatment, T, CONTROL, control, C)', @n, 'FIX',
     N'Lọc grp = ''T'' bỏ sót phần lớn nhóm thử nghiệm';
SELECT @n = COUNT(*) FROM clean.campaign_member WHERE is_contaminated = 1;
EXEC audit.usp_log_issue 'raw.campaign_reborrow', 'CMP-03_CONTAMINATION', N'Khách nhóm đối chứng (C) vẫn nhận được SMS', @n, 'FLAG',
     N'Uplift bị kéo nhỏ lại; giữ nguyên phân nhóm (intention-to-treat), báo cáo kèm số khách bị nhiễm';
INSERT INTO audit.run_log (step, rows_out) SELECT '15_clean_campaign', COUNT(*) FROM clean.campaign_member;
GO

GO

/* ######################## 20_dims.sql ######################## */
/* =====================================================================
   20_dims.sql   Lớp DW: các bảng dimension
   Quy ước chung (giải thích trong DECISIONS.md, mục DW-*):
   - Khóa thay thế (surrogate key) kiểu số nguyên cho mọi dim; khóa nghiệp vụ giữ lại, có UNIQUE.
   - Mỗi dim có một dòng "Không rõ" với khóa -1: fact không bao giờ có khóa NULL,
     nên INNER JOIN fact-dim không làm rơi dòng và tổng theo chiều luôn bằng tổng toàn công ty.
   - Thuộc tính lấy giá trị mới nhất (SCD loại 1).
   ===================================================================== */
USE PawnCo;
GO
/* Fact tham chiếu dim bằng FOREIGN KEY, nên phải xóa fact trước khi dựng lại dim */
DROP TABLE IF EXISTS dw.fact_dpd_transition, dw.fact_collateral_recovery, dw.fact_agency_case, dw.dim_roll_state;   -- 35_facts_risk.sql: phải xóa trước vì có FOREIGN KEY tới các bảng dưới
DROP TABLE IF EXISTS dw.fact_loan_month, dw.fact_payment, dw.fact_loan, dw.fact_application,
                     dw.fact_collection_action, dw.fact_campaign_member;
DROP TABLE IF EXISTS dw.dim_date, dw.dim_branch, dw.dim_channel, dw.dim_product, dw.dim_customer,
                     dw.dim_dpd_bucket, dw.dim_agency;
GO

/* ---------- dim_date: 1 dòng = 1 ngày, 2022-01-01 đến 2027-12-31 ---------- */
CREATE TABLE dw.dim_date (
    date_key       INT          NOT NULL CONSTRAINT pk_dim_date PRIMARY KEY,   -- yyyymmdd: đọc được, sắp xếp đúng
    full_date      DATE         NOT NULL CONSTRAINT uq_dim_date UNIQUE,
    [year]         SMALLINT     NOT NULL,
    quarter_label  CHAR(6)      NOT NULL,      -- 2026Q3
    month_label    CHAR(7)      NOT NULL,      -- 2026-09
    month_start    DATE         NOT NULL,
    month_end      DATE         NOT NULL,
    is_month_end   BIT          NOT NULL,
    iso_weekday    TINYINT      NOT NULL       -- 1 = Thứ Hai, không phụ thuộc cài đặt DATEFIRST
);
INSERT INTO dw.dim_date
SELECT CONVERT(INT, CONVERT(CHAR(8), d, 112)), d, YEAR(d),
       CONCAT(YEAR(d), 'Q', DATEPART(QUARTER, d)), CONVERT(CHAR(7), d, 126),
       DATEFROMPARTS(YEAR(d), MONTH(d), 1), EOMONTH(d),
       CASE WHEN d = EOMONTH(d) THEN 1 ELSE 0 END,
       (DATEDIFF(DAY, '19000101', d) % 7) + 1                -- 1900-01-01 là Thứ Hai
FROM (SELECT DATEADD(DAY, value, CAST('2022-01-01' AS DATE)) AS d
      FROM GENERATE_SERIES(0, DATEDIFF(DAY, '2022-01-01', '2027-12-31'))) AS s;
INSERT INTO dw.dim_date VALUES (-1, '1900-01-01', 1900, 'N/A', 'N/A', '1900-01-01', '1900-01-31', 0, 1);   -- "chưa xảy ra"
GO

/* ---------- dim_branch ---------- */
CREATE TABLE dw.dim_branch (
    branch_key     SMALLINT IDENTITY(1,1) NOT NULL CONSTRAINT pk_dim_branch PRIMARY KEY,
    branch_name    VARCHAR(20)   NOT NULL CONSTRAINT uq_dim_branch UNIQUE,
    branch_no      SMALLINT      NULL,
    open_month     DATE          NULL,
    close_month    DATE          NULL,
    branch_state   NVARCHAR(20)  NOT NULL
);
SET IDENTITY_INSERT dw.dim_branch ON;
INSERT INTO dw.dim_branch (branch_key, branch_name, branch_no, open_month, close_month, branch_state)
VALUES (-1, '(Unknown)', NULL, NULL, NULL, N'Không rõ');
SET IDENTITY_INSERT dw.dim_branch OFF;
INSERT INTO dw.dim_branch (branch_name, branch_no, open_month, close_month, branch_state)
SELECT branch_name, branch_no, open_month, close_month,
       CASE WHEN close_month IS NULL THEN N'Đang hoạt động' ELSE N'Đã đóng' END
FROM clean.branch
ORDER BY branch_no;
GO

/* ---------- dim_channel: phân cấp 2 tầng (nhóm kênh → kênh) làm phẳng trong 1 bảng (star, không snowflake) ---------- */
CREATE TABLE dw.dim_channel (
    channel_key        SMALLINT IDENTITY(1,1) NOT NULL CONSTRAINT pk_dim_channel PRIMARY KEY,
    channel_name       NVARCHAR(50)  NOT NULL CONSTRAINT uq_dim_channel UNIQUE,
    channel_group_code VARCHAR(10)   NOT NULL,
    channel_group_name NVARCHAR(40)  NOT NULL
);
SET IDENTITY_INSERT dw.dim_channel ON;
INSERT INTO dw.dim_channel (channel_key, channel_name, channel_group_code, channel_group_name)
VALUES (-1, N'(Không rõ)', 'OTHER', N'Kênh khác / không rõ');
SET IDENTITY_INSERT dw.dim_channel OFF;
INSERT INTO dw.dim_channel (channel_name, channel_group_code, channel_group_name)
SELECT c.channel, g.code, g.name
FROM (SELECT DISTINCT cus_source AS channel FROM clean.loan_tape WHERE cus_source IS NOT NULL) AS c
CROSS APPLY (SELECT CASE WHEN c.channel LIKE N'CH -%' THEN 'CH' WHEN c.channel LIKE N'HQ -%' THEN 'HQ' ELSE 'OTHER' END AS code) AS k
CROSS APPLY (SELECT k.code AS code,
                    CASE k.code WHEN 'CH' THEN N'Chi nhánh tự tìm khách' WHEN 'HQ' THEN N'Trung tâm chuyển về'
                                ELSE N'Kênh khác / không rõ' END AS name) AS g
ORDER BY g.code, c.channel;
GO

/* ---------- dim_product ---------- */
CREATE TABLE dw.dim_product (
    product_key      SMALLINT IDENTITY(1,1) NOT NULL CONSTRAINT pk_dim_product PRIMARY KEY,
    loan_type        VARCHAR(20)   NOT NULL CONSTRAINT uq_dim_product UNIQUE,
    collateral_type  VARCHAR(12)   NOT NULL,
    product_family   NVARCHAR(20)  NOT NULL
);
INSERT INTO dw.dim_product (loan_type, collateral_type, product_family)
SELECT DISTINCT loan_type, collateral_type,
       CASE collateral_type WHEN 'CAR' THEN N'Ô tô' ELSE N'Xe máy' END
FROM clean.loan_tape;
GO

/* ---------- dim_customer: thuộc tính ở lần xuất hiện mới nhất, kèm số khoản vay ---------- */
CREATE TABLE dw.dim_customer (
    customer_key     INT IDENTITY(1,1) NOT NULL CONSTRAINT pk_dim_customer PRIMARY KEY,
    customer_id      INT            NOT NULL CONSTRAINT uq_dim_customer UNIQUE,
    province         NVARCHAR(50)   NULL,
    work_type        VARCHAR(30)    NULL,
    residence_type   VARCHAR(5)     NULL,
    first_loan_date  DATE           NULL,
    loan_count       INT            NOT NULL,
    customer_segment NVARCHAR(20)   NOT NULL      -- Khách mới / Khách quay lại
);
SET IDENTITY_INSERT dw.dim_customer ON;
INSERT INTO dw.dim_customer (customer_key, customer_id, province, work_type, residence_type, first_loan_date, loan_count, customer_segment)
VALUES (-1, -1, NULL, NULL, NULL, NULL, 0, N'Không rõ');
SET IDENTITY_INSERT dw.dim_customer OFF;
WITH latest AS (
    SELECT customer_id, province, work_type, residence_type,
           ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY snapshot_date DESC, start_date DESC, loan_id DESC) AS rn
    FROM clean.loan_tape
),
agg AS (
    SELECT customer_id, MIN(start_date) AS first_loan_date, COUNT(DISTINCT loan_id) AS loan_count
    FROM clean.loan_tape GROUP BY customer_id
)
INSERT INTO dw.dim_customer (customer_id, province, work_type, residence_type, first_loan_date, loan_count, customer_segment)
SELECT l.customer_id, l.province, l.work_type, l.residence_type, a.first_loan_date, a.loan_count,
       CASE WHEN a.loan_count > 1 THEN N'Khách quay lại' ELSE N'Khách mới' END
FROM latest AS l
JOIN agg AS a ON a.customer_id = l.customer_id
WHERE l.rn = 1;
GO

/* ---------- dim_dpd_bucket: bảng tĩnh, ngưỡng nằm ở dữ liệu thay vì rải CASE WHEN khắp nơi ---------- */
CREATE TABLE dw.dim_dpd_bucket (
    dpd_bucket_key  TINYINT       NOT NULL CONSTRAINT pk_dim_dpd_bucket PRIMARY KEY,
    bucket_label    NVARCHAR(20)  NOT NULL,
    dpd_min         INT           NOT NULL,
    dpd_max         INT           NOT NULL,
    is_par30        BIT           NOT NULL,
    is_npl          BIT           NOT NULL
);
INSERT INTO dw.dim_dpd_bucket VALUES
    (0, N'0. Trong hạn', 0, 0, 0, 0), (1, N'1. DPD 1-30', 1, 30, 0, 0), (2, N'2. DPD 31-60', 31, 60, 1, 0),
    (3, N'3. DPD 61-90', 61, 90, 1, 0), (4, N'4. DPD >90', 91, 2147483647, 1, 1);
GO

/* ---------- dim_agency: hợp đồng phí của 3 agency ---------- */
CREATE TABLE dw.dim_agency (
    agency_key   TINYINT IDENTITY(1,1) NOT NULL CONSTRAINT pk_dim_agency PRIMARY KEY,
    agency_code  CHAR(1)        NOT NULL CONSTRAINT uq_dim_agency UNIQUE,
    fee_model    VARCHAR(20)    NOT NULL,
    fee_value    DECIMAL(18,4)  NOT NULL
);
INSERT INTO dw.dim_agency (agency_code, fee_model, fee_value)
SELECT TRIM(AGENCY), TRIM(FEE_MODEL), TRY_CONVERT(DECIMAL(18,4), FEE_VALUE)
FROM raw.ref_agency_contract ORDER BY AGENCY;
GO
INSERT INTO audit.run_log (step, rows_out)
SELECT '20_dims', (SELECT COUNT(*) FROM dw.dim_date) + (SELECT COUNT(*) FROM dw.dim_branch) + (SELECT COUNT(*) FROM dw.dim_channel)
                + (SELECT COUNT(*) FROM dw.dim_product) + (SELECT COUNT(*) FROM dw.dim_customer)
                + (SELECT COUNT(*) FROM dw.dim_dpd_bucket) + (SELECT COUNT(*) FROM dw.dim_agency);
GO

GO

/* ######################## 30_facts.sql ######################## */
/* =====================================================================
   30_facts.sql   Lớp DW: các bảng fact
   Ba loại fact trong lending, chọn đúng loại theo câu hỏi nghiệp vụ:
     Transaction        : fact_payment, fact_application, fact_collection_action   (cộng được theo mọi chiều)
     Periodic snapshot  : fact_loan_month                                          (dư nợ: KHÔNG cộng qua tháng)
     Accumulating snap. : fact_loan                                                (1 dòng/hợp đồng, cập nhật theo vòng đời)
   Mọi khóa dim là NOT NULL + FOREIGN KEY: không thể nạp một dòng fact không nối được dim.
   ===================================================================== */
USE PawnCo;
GO
DROP TABLE IF EXISTS dw.fact_dpd_transition, dw.fact_collateral_recovery, dw.fact_agency_case, dw.dim_roll_state;   -- 35_facts_risk.sql: phải xóa trước vì có FOREIGN KEY tới các bảng dưới
DROP TABLE IF EXISTS dw.fact_loan_month, dw.fact_payment, dw.fact_loan, dw.fact_application,
                     dw.fact_collection_action, dw.fact_campaign_member;
GO
/* Thuộc tính hiện tại của hợp đồng. Chi nhánh lấy ở kỳ chốt mới nhất; kênh lấy giá trị KHÁC NULL mới nhất
   (LT-02, LT-03). Mọi fact dùng chung view này nên một hợp đồng luôn thuộc đúng một chi nhánh, một kênh. */
CREATE OR ALTER VIEW clean.v_loan_current AS
WITH ranked AS (
    SELECT t.*,
           ROW_NUMBER() OVER (PARTITION BY t.loan_id ORDER BY t.snapshot_date DESC) AS rn_latest
    FROM clean.loan_tape AS t
),
channel_latest AS (
    SELECT loan_id, cus_source,
           ROW_NUMBER() OVER (PARTITION BY loan_id ORDER BY snapshot_date DESC) AS rn
    FROM clean.loan_tape
    WHERE cus_source IS NOT NULL
)
SELECT r.loan_id, r.customer_id, r.branch_name, c.cus_source AS channel, r.loan_type, r.start_date,
       r.terminated_date, r.write_off_date, r.loan_status, r.amount, r.original_balance, r.collateral_value,
       r.credit_score, r.is_fpd, r.os, r.dpd, r.snapshot_date
FROM ranked AS r
LEFT JOIN channel_latest AS c ON c.loan_id = r.loan_id AND c.rn = 1
WHERE r.rn_latest = 1;
GO
/* Bảng tra khóa cho mỗi hợp đồng, dựng một lần, dùng cho cả 4 fact. */
DROP TABLE IF EXISTS #loan_keys;
SELECT v.loan_id,
       ISNULL(c.customer_key, -1) AS customer_key,
       ISNULL(b.branch_key,   -1) AS branch_key,
       ISNULL(ch.channel_key, -1) AS channel_key,
       p.product_key,
       v.start_date
INTO #loan_keys
FROM clean.v_loan_current AS v
LEFT JOIN dw.dim_customer AS c  ON c.customer_id  = v.customer_id
LEFT JOIN dw.dim_branch   AS b  ON b.branch_name  = v.branch_name
LEFT JOIN dw.dim_channel  AS ch ON ch.channel_name = v.channel
JOIN      dw.dim_product  AS p  ON p.loan_type    = v.loan_type;
CREATE UNIQUE CLUSTERED INDEX cx ON #loan_keys (loan_id);

/* ============ 1. fact_loan_month: periodic snapshot, 1 dòng = 1 hợp đồng × 1 tháng ============ */
CREATE TABLE dw.fact_loan_month (
    month_date_key  INT            NOT NULL CONSTRAINT fk_flm_date     REFERENCES dw.dim_date (date_key),
    loan_id         VARCHAR(12)    NOT NULL,
    customer_key    INT            NOT NULL CONSTRAINT fk_flm_customer REFERENCES dw.dim_customer (customer_key),
    branch_key      SMALLINT       NOT NULL CONSTRAINT fk_flm_branch   REFERENCES dw.dim_branch (branch_key),
    channel_key     SMALLINT       NOT NULL CONSTRAINT fk_flm_channel  REFERENCES dw.dim_channel (channel_key),
    product_key     SMALLINT       NOT NULL CONSTRAINT fk_flm_product  REFERENCES dw.dim_product (product_key),
    dpd_bucket_key  TINYINT        NOT NULL CONSTRAINT fk_flm_bucket   REFERENCES dw.dim_dpd_bucket (dpd_bucket_key),
    status_group    VARCHAR(6)     NOT NULL,
    mob             SMALLINT       NOT NULL,      -- month on book: số tháng kể từ tháng giải ngân
    os              DECIMAL(18,2)  NOT NULL,      -- semi-additive: cộng theo chi nhánh/kênh được, KHÔNG cộng qua tháng
    dpd             INT            NOT NULL,
    source_system   VARCHAR(10)    NOT NULL,
    CONSTRAINT pk_fact_loan_month PRIMARY KEY NONCLUSTERED (month_date_key, loan_id)
);
INSERT INTO dw.fact_loan_month WITH (TABLOCK)
SELECT CONVERT(INT, CONVERT(CHAR(8), m.month_end, 112)), m.loan_id,
       k.customer_key, k.branch_key, k.channel_key, k.product_key,
       bk.dpd_bucket_key, m.status_group,
       DATEDIFF(MONTH, k.start_date, m.month_end), m.os, m.dpd, m.source
FROM clean.loan_month AS m
JOIN #loan_keys AS k ON k.loan_id = m.loan_id
JOIN dw.dim_dpd_bucket AS bk ON m.dpd BETWEEN bk.dpd_min AND bk.dpd_max;
/* Columnstore: bảng fact lớn chủ yếu bị đọc để tổng hợp theo vài cột -> nén theo cột, quét nhanh hơn nhiều lần. */
CREATE CLUSTERED COLUMNSTORE INDEX ccx_fact_loan_month ON dw.fact_loan_month;
GO

/* ============ 2. fact_loan: accumulating snapshot, 1 dòng = 1 hợp đồng ============ */
CREATE TABLE dw.fact_loan (
    loan_id              VARCHAR(12)    NOT NULL CONSTRAINT pk_fact_loan PRIMARY KEY,
    customer_key         INT            NOT NULL CONSTRAINT fk_fl_customer REFERENCES dw.dim_customer (customer_key),
    branch_key           SMALLINT       NOT NULL CONSTRAINT fk_fl_branch   REFERENCES dw.dim_branch (branch_key),
    channel_key          SMALLINT       NOT NULL CONSTRAINT fk_fl_channel  REFERENCES dw.dim_channel (channel_key),
    product_key          SMALLINT       NOT NULL CONSTRAINT fk_fl_product  REFERENCES dw.dim_product (product_key),
    disbursed_date_key   INT            NOT NULL CONSTRAINT fk_fl_disb     REFERENCES dw.dim_date (date_key),
    terminated_date_key  INT            NOT NULL CONSTRAINT fk_fl_term     REFERENCES dw.dim_date (date_key),   -- -1 = chưa tất toán
    write_off_date_key   INT            NOT NULL CONSTRAINT fk_fl_wo       REFERENCES dw.dim_date (date_key),   -- -1 = chưa xóa nợ
    cohort_quarter       CHAR(6)        NOT NULL,
    current_status       VARCHAR(20)    NOT NULL,
    amount               DECIMAL(18,2)  NOT NULL,
    original_balance     DECIMAL(18,2)  NULL,
    collateral_value     DECIMAL(18,2)  NULL,
    ltv                  DECIMAL(9,4)   NULL,          -- loan-to-value: amount / giá trị tài sản
    credit_score         DECIMAL(6,3)   NULL,
    is_fpd               BIT            NULL,
    first_dpd30_mob      SMALLINT       NULL,          -- MOB đầu tiên DPD > 30; NULL = chưa từng; dùng cho vintage
    last_os              DECIMAL(18,2)  NULL,
    last_dpd             INT            NULL,
    last_snapshot_date   DATE           NOT NULL
);
WITH first30 AS (
    SELECT loan_id, MIN(mob) AS first_dpd30_mob
    FROM dw.fact_loan_month WHERE dpd > 30 GROUP BY loan_id
)
INSERT INTO dw.fact_loan
SELECT v.loan_id, k.customer_key, k.branch_key, k.channel_key, k.product_key,
       CONVERT(INT, CONVERT(CHAR(8), v.start_date, 112)),
       ISNULL(CONVERT(INT, CONVERT(CHAR(8), v.terminated_date, 112)), -1),
       ISNULL(CONVERT(INT, CONVERT(CHAR(8), v.write_off_date, 112)), -1),
       CONCAT(YEAR(v.start_date), 'Q', DATEPART(QUARTER, v.start_date)),
       v.loan_status, v.amount, v.original_balance, v.collateral_value,
       CASE WHEN v.collateral_value >= 1000000                    -- LT-04: giá trị tài sản < 1 triệu là lỗi đơn vị, không tính LTV
            THEN CAST(v.amount / v.collateral_value AS DECIMAL(9,4)) END,
       v.credit_score, v.is_fpd, f.first_dpd30_mob, v.os, v.dpd, v.snapshot_date
FROM clean.v_loan_current AS v
JOIN #loan_keys AS k ON k.loan_id = v.loan_id
LEFT JOIN first30 AS f ON f.loan_id = v.loan_id;
GO

/* ============ 3. fact_payment: transaction, 1 dòng = 1 giao dịch ============ */
CREATE TABLE dw.fact_payment (
    txn_id        VARCHAR(12)    NOT NULL CONSTRAINT pk_fact_payment PRIMARY KEY NONCLUSTERED,
    txn_date_key  INT            NOT NULL CONSTRAINT fk_fp_date    REFERENCES dw.dim_date (date_key),
    loan_id       VARCHAR(12)    NOT NULL CONSTRAINT fk_fp_loan    REFERENCES dw.fact_loan (loan_id),
    customer_key  INT            NOT NULL CONSTRAINT fk_fp_customer REFERENCES dw.dim_customer (customer_key),
    branch_key    SMALLINT       NOT NULL CONSTRAINT fk_fp_branch  REFERENCES dw.dim_branch (branch_key),
    channel_key   SMALLINT       NOT NULL CONSTRAINT fk_fp_channel REFERENCES dw.dim_channel (channel_key),
    product_key   SMALLINT       NOT NULL CONSTRAINT fk_fp_product REFERENCES dw.dim_product (product_key),
    pay_channel   VARCHAR(20)    NOT NULL,
    txn_type      VARCHAR(10)    NOT NULL,
    amount        DECIMAL(18,2)  NOT NULL,
    principal     DECIMAL(18,2)  NOT NULL,
    fee_interest  DECIMAL(18,2)  NOT NULL,
    is_reversed   BIT            NOT NULL
);
INSERT INTO dw.fact_payment WITH (TABLOCK)
SELECT p.txn_id, CONVERT(INT, CONVERT(CHAR(8), p.txn_date, 112)), p.loan_id,
       k.customer_key, k.branch_key, k.channel_key, k.product_key,
       p.pay_channel, p.txn_type, p.amount, p.principal, p.fee_interest, p.is_reversed
FROM clean.payment AS p
JOIN #loan_keys AS k ON k.loan_id = p.loan_id;
CREATE CLUSTERED COLUMNSTORE INDEX ccx_fact_payment ON dw.fact_payment;
GO

/* ============ 4. fact_application: transaction, 1 dòng = 1 hồ sơ vay ============ */
CREATE TABLE dw.fact_application (
    app_id            VARCHAR(12)    NOT NULL CONSTRAINT pk_fact_application PRIMARY KEY,
    created_date_key  INT            NOT NULL CONSTRAINT fk_fa_date    REFERENCES dw.dim_date (date_key),
    branch_key        SMALLINT       NOT NULL CONSTRAINT fk_fa_branch  REFERENCES dw.dim_branch (branch_key),
    channel_key       SMALLINT       NOT NULL CONSTRAINT fk_fa_channel REFERENCES dw.dim_channel (channel_key),
    customer_key      INT            NOT NULL CONSTRAINT fk_fa_customer REFERENCES dw.dim_customer (customer_key),  -- -1: khách bị từ chối chưa từng vay
    submit_device     VARCHAR(10)    NOT NULL,
    asset_type        VARCHAR(12)    NOT NULL,
    decision          VARCHAR(10)    NOT NULL,
    is_approved       TINYINT        NOT NULL,      -- tỷ lệ duyệt = SUM(is_approved) / SUM(is_decided)
    is_decided        TINYINT        NOT NULL,      -- 1 = đã có quyết định (APPROVED/REJECTED); khách tự hủy không vào mẫu số
    requested_amount  DECIMAL(18,2)  NOT NULL,
    appraised_value   DECIMAL(18,2)  NULL,
    reject_reason     NVARCHAR(50)   NULL,
    loan_id           VARCHAR(12)    NULL           -- hồ sơ được duyệt nối sang fact_loan
);
INSERT INTO dw.fact_application
SELECT a.app_id, CONVERT(INT, CONVERT(CHAR(8), a.created_date, 112)),
       ISNULL(b.branch_key, -1), ISNULL(ch.channel_key, -1), ISNULL(c.customer_key, -1),
       a.submit_device, a.asset_type, a.decision, CASE WHEN a.decision = 'APPROVED' THEN 1 ELSE 0 END,
       CASE WHEN a.decision IN ('APPROVED', 'REJECTED') THEN 1 ELSE 0 END,
       a.requested_amount, a.appraised_value, a.reject_reason, a.loan_id
FROM clean.application AS a
LEFT JOIN dw.dim_branch   AS b  ON b.branch_name   = a.branch_name
LEFT JOIN dw.dim_channel  AS ch ON ch.channel_name = a.channel
LEFT JOIN dw.dim_customer AS c  ON c.customer_id   = a.customer_id;
GO

/* ============ 5. fact_collection_action: transaction, 1 dòng = 1 lần tác động ============ */
CREATE TABLE dw.fact_collection_action (
    action_id         INT            NOT NULL CONSTRAINT pk_fact_collection_action PRIMARY KEY,
    action_date_key   INT            NOT NULL CONSTRAINT fk_fca_date   REFERENCES dw.dim_date (date_key),
    agency_key        TINYINT        NOT NULL CONSTRAINT fk_fca_agency REFERENCES dw.dim_agency (agency_key),
    loan_id           VARCHAR(12)    NOT NULL,
    branch_key        SMALLINT       NOT NULL CONSTRAINT fk_fca_branch REFERENCES dw.dim_branch (branch_key),
    action_channel    VARCHAR(10)    NOT NULL,     -- CALL / SMS / FIELD: ít giá trị, để thẳng trong fact (degenerate)
    result            VARCHAR(12)    NOT NULL,
    ptp_amount        DECIMAL(18,2)  NULL,
    is_after_paid     BIT            NOT NULL
);
INSERT INTO dw.fact_collection_action WITH (TABLOCK)
SELECT x.action_id, CONVERT(INT, CONVERT(CHAR(8), x.action_date, 112)), ag.agency_key, x.loan_id,
       ISNULL(k.branch_key, -1), x.channel, x.result, x.ptp_amount, x.is_after_paid
FROM clean.collection_action AS x
JOIN dw.dim_agency AS ag ON ag.agency_code = x.agency
LEFT JOIN #loan_keys AS k ON k.loan_id = x.loan_id;
GO

/* ============ 6. fact_campaign_member: 1 dòng = 1 khách × 1 chiến dịch ============ */
CREATE TABLE dw.fact_campaign_member (
    campaign_id       VARCHAR(20)  NOT NULL,
    customer_key      INT          NOT NULL CONSTRAINT fk_fcm_customer REFERENCES dw.dim_customer (customer_key),
    send_date_key     INT          NOT NULL CONSTRAINT fk_fcm_date     REFERENCES dw.dim_date (date_key),
    wave              CHAR(7)      NOT NULL,
    grp               CHAR(1)      NOT NULL,
    sms_delivered     TINYINT      NOT NULL,
    is_contaminated   TINYINT      NOT NULL,
    converted_60d     TINYINT      NOT NULL,       -- giải ngân hợp đồng mới trong 60 ngày sau ngày gửi
    CONSTRAINT pk_fact_campaign_member PRIMARY KEY (campaign_id, customer_key)
);
INSERT INTO dw.fact_campaign_member
SELECT m.campaign_id, ISNULL(c.customer_key, -1), CONVERT(INT, CONVERT(CHAR(8), m.send_date, 112)),
       m.wave, m.grp, m.sms_delivered, m.is_contaminated,
       CASE WHEN EXISTS (SELECT 1 FROM dw.fact_loan AS l
                         JOIN dw.dim_date AS d ON d.date_key = l.disbursed_date_key
                         WHERE l.customer_key = c.customer_key
                           AND d.full_date >  m.send_date
                           AND d.full_date <= DATEADD(DAY, 60, m.send_date))
            THEN 1 ELSE 0 END
FROM clean.campaign_member AS m
LEFT JOIN dw.dim_customer AS c ON c.customer_id = m.customer_id;
GO
DECLARE @n INT;
SELECT @n = COUNT(*) FROM clean.v_loan_current WHERE collateral_value IS NULL OR collateral_value < 1000000;
EXEC audit.usp_log_issue 'raw.loan_tape', 'LT-04_COLLATERAL_VALUE', N'Giá trị tài sản trống hoặc phi lý (ví dụ 18 đồng cho khoản vay 10 triệu: lỗi đơn vị)', @n, 'FLAG',
     N'Một dòng LTV = 555.555 làm LTV trung bình toàn danh mục vô nghĩa; để LTV = NULL cho các dòng này';
INSERT INTO audit.run_log (step, rows_out)
SELECT '30_facts', (SELECT COUNT(*) FROM dw.fact_loan_month) + (SELECT COUNT(*) FROM dw.fact_loan) + (SELECT COUNT(*) FROM dw.fact_payment)
                 + (SELECT COUNT(*) FROM dw.fact_application) + (SELECT COUNT(*) FROM dw.fact_collection_action)
                 + (SELECT COUNT(*) FROM dw.fact_campaign_member);
SELECT 'fact_loan_month' AS fact_table, COUNT(*) AS row_count FROM dw.fact_loan_month
UNION ALL SELECT 'fact_loan', COUNT(*) FROM dw.fact_loan
UNION ALL SELECT 'fact_payment', COUNT(*) FROM dw.fact_payment
UNION ALL SELECT 'fact_application', COUNT(*) FROM dw.fact_application
UNION ALL SELECT 'fact_collection_action', COUNT(*) FROM dw.fact_collection_action
UNION ALL SELECT 'fact_campaign_member', COUNT(*) FROM dw.fact_campaign_member;
GO

GO

/* ######################## 35_facts_risk.sql ######################## */
/* =====================================================================
   35_facts_risk.sql   Lớp DW: 3 fact cho rủi ro và thu hồi, dựng trên các fact của 30_facts.sql
     fact_dpd_transition      : 1 dòng = 1 hợp đồng × 1 lần sang tháng (cuối tháng trước → cuối tháng này)
                                -> roll rate, cure rate, flow rate
     fact_collateral_recovery : 1 dòng = 1 hợp đồng bị xóa nợ -> thanh lý tài sản, tỷ lệ thu hồi, LGD
     fact_agency_case         : 1 dòng = 1 agency × 1 hợp đồng được giao -> tiền thu, phí, chi phí trên mỗi đồng thu
   Nguyên tắc: logic theo từng dòng (nối tháng kế tiếp, gán trạng thái thoát, áp công thức phí) làm MỘT lần ở đây.
   Power BI chỉ còn cộng và chia, nên số trên dashboard và số SQL luôn cùng một định nghĩa.
   Quyết định chi tiết: docs/DECISIONS.md, mục RR-*, REC-*, AGC-*.
   ===================================================================== */
USE PawnCo;
GO
DROP TABLE IF EXISTS dw.fact_dpd_transition, dw.fact_collateral_recovery, dw.fact_agency_case, dw.dim_roll_state;
GO

/* ---------- dim_roll_state: trạng thái của một hợp đồng tại một ngày chốt ----------
   Khóa 0-4 trùng dpd_bucket_key của dim_dpd_bucket (chỉ cho hợp đồng ACTIVE).
   Thêm 2 trạng thái xóa nợ và 2 trạng thái thoát, để mỗi dòng của ma trận roll rate cộng đúng 100%. */
CREATE TABLE dw.dim_roll_state (
    state_key    TINYINT       NOT NULL CONSTRAINT pk_dim_roll_state PRIMARY KEY,   -- cũng là thứ tự hiển thị
    state_label  NVARCHAR(30)  NOT NULL,
    state_group  NVARCHAR(20)  NOT NULL,
    is_par30     BIT           NOT NULL,
    is_exit      BIT           NOT NULL       -- 1 = hợp đồng rời danh mục trong tháng
);
INSERT INTO dw.dim_roll_state VALUES
    (0, N'0. Trong hạn',            N'Đang vay',     0, 0),
    (1, N'1. DPD 1-30',             N'Đang vay',     0, 0),
    (2, N'2. DPD 31-60',            N'Đang vay',     1, 0),
    (3, N'3. DPD 61-90',            N'Đang vay',     1, 0),
    (4, N'4. DPD >90',              N'Đang vay',     1, 0),
    (5, N'5. Xóa nợ cấp 1',         N'Xóa nợ',       1, 0),
    (6, N'6. Xóa nợ',               N'Xóa nợ',       1, 0),
    (7, N'7. Tất toán',             N'Rời danh mục', 0, 1),
    (8, N'8. Rời tape (không rõ)',  N'Rời danh mục', 0, 1);
GO

/* ============ 1. fact_dpd_transition ============
   Mỗi dòng của fact_loan_month (trừ tháng chốt cuối) sinh đúng một dòng chuyển trạng thái.
   Hợp đồng không còn ở tháng sau:
     - có ngày tất toán trong tháng đó              -> 7. Tất toán
     - không có ngày tất toán                        -> 8. Rời tape (RR-01: KHÔNG gộp vào tất toán)
   Hợp đồng mới giải ngân trong tháng không có "đầu kỳ" nên không có dòng ở tháng đó (đúng định nghĩa roll rate). */
DROP TABLE IF EXISTS #months;
SELECT month_date_key, LEAD(month_date_key) OVER (ORDER BY month_date_key) AS next_key
INTO #months
FROM (SELECT DISTINCT month_date_key FROM dw.fact_loan_month) AS m;

CREATE TABLE dw.fact_dpd_transition (
    month_date_key       INT            NOT NULL CONSTRAINT fk_fdt_date     REFERENCES dw.dim_date (date_key),   -- tháng ĐẾN (cuối kỳ)
    from_month_date_key  INT            NOT NULL,                                                              -- tháng đầu kỳ, để truy vết
    loan_id              VARCHAR(12)    NOT NULL CONSTRAINT fk_fdt_loan     REFERENCES dw.fact_loan (loan_id),
    customer_key         INT            NOT NULL CONSTRAINT fk_fdt_customer REFERENCES dw.dim_customer (customer_key),
    branch_key           SMALLINT       NOT NULL CONSTRAINT fk_fdt_branch   REFERENCES dw.dim_branch (branch_key),
    channel_key          SMALLINT       NOT NULL CONSTRAINT fk_fdt_channel  REFERENCES dw.dim_channel (channel_key),
    product_key          SMALLINT       NOT NULL CONSTRAINT fk_fdt_product  REFERENCES dw.dim_product (product_key),
    from_state_key       TINYINT        NOT NULL CONSTRAINT fk_fdt_from     REFERENCES dw.dim_roll_state (state_key),
    to_state_key         TINYINT        NOT NULL CONSTRAINT fk_fdt_to       REFERENCES dw.dim_roll_state (state_key),
    mob                  SMALLINT       NOT NULL,      -- MOB ở tháng đầu kỳ
    os_from              DECIMAL(18,2)  NOT NULL,      -- dư nợ đầu kỳ: trọng số của roll rate theo tiền
    os_to                DECIMAL(18,2)  NOT NULL,      -- dư nợ cuối kỳ; 0 khi hợp đồng rời danh mục
    dpd_from             INT            NOT NULL,
    dpd_to               INT            NULL,          -- NULL khi hợp đồng rời danh mục
    CONSTRAINT pk_fact_dpd_transition PRIMARY KEY NONCLUSTERED (month_date_key, loan_id)
);
INSERT INTO dw.fact_dpd_transition WITH (TABLOCK)
SELECT m.next_key, f.month_date_key, f.loan_id, f.customer_key, f.branch_key, f.channel_key, f.product_key,
       CASE f.status_group WHEN 'ACTIVE' THEN f.dpd_bucket_key WHEN 'WO1' THEN 5 ELSE 6 END,
       CASE WHEN n.loan_id IS NOT NULL
                 THEN CASE n.status_group WHEN 'ACTIVE' THEN n.dpd_bucket_key WHEN 'WO1' THEN 5 ELSE 6 END
            WHEN l.terminated_date_key > f.month_date_key AND l.terminated_date_key <= m.next_key THEN 7
            ELSE 8 END,
       f.mob, f.os, ISNULL(n.os, 0), f.dpd, n.dpd
FROM dw.fact_loan_month AS f
JOIN #months AS m ON m.month_date_key = f.month_date_key AND m.next_key IS NOT NULL
JOIN dw.fact_loan AS l ON l.loan_id = f.loan_id
LEFT JOIN dw.fact_loan_month AS n ON n.loan_id = f.loan_id AND n.month_date_key = m.next_key;
CREATE CLUSTERED COLUMNSTORE INDEX ccx_fact_dpd_transition ON dw.fact_dpd_transition;
GO

/* ============ 2. fact_collateral_recovery ============
   Nguồn: clean.collateral_recovery (1 dòng / hợp đồng xóa nợ). Bảng này đã có từ lớp clean nhưng trước đây chưa lên dw.
   REC-01: dư nợ tại ngày xóa nợ = dư nợ ở kỳ chốt ĐẦU TIÊN hợp đồng mang trạng thái WO1/WO.
           Hợp đồng xóa nợ trước 01/2025 lấy kỳ 01/2025 (dư nợ sau xóa nợ gần như không đổi: 288/3.878 HĐ có thay đổi).
   REC-02: tiền khách tự trả sau ngày xóa nợ để ở cột riêng, KHÔNG cộng vào tiền bán tài sản
           (đã đối chiếu: không giao dịch nào trùng số tiền bán, tổng chỉ ~0,4% tiền bán). */
CREATE TABLE dw.fact_collateral_recovery (
    loan_id               VARCHAR(12)    NOT NULL CONSTRAINT pk_fact_collateral_recovery PRIMARY KEY
                                                  CONSTRAINT fk_fcr_loan     REFERENCES dw.fact_loan (loan_id),
    customer_key          INT            NOT NULL CONSTRAINT fk_fcr_customer REFERENCES dw.dim_customer (customer_key),
    branch_key            SMALLINT       NOT NULL CONSTRAINT fk_fcr_branch   REFERENCES dw.dim_branch (branch_key),
    channel_key           SMALLINT       NOT NULL CONSTRAINT fk_fcr_channel  REFERENCES dw.dim_channel (channel_key),
    product_key           SMALLINT       NOT NULL CONSTRAINT fk_fcr_product  REFERENCES dw.dim_product (product_key),
    write_off_date_key    INT            NOT NULL CONSTRAINT fk_fcr_wo       REFERENCES dw.dim_date (date_key),
    liquidation_date_key  INT            NOT NULL CONSTRAINT fk_fcr_liq      REFERENCES dw.dim_date (date_key),   -- -1 = chưa bán
    write_off_level       VARCHAR(3)     NOT NULL,      -- WO1 = xóa nợ cấp 1, WO = xóa nợ
    asset_type            VARCHAR(12)    NOT NULL,
    recovery_status       VARCHAR(8)     NOT NULL CONSTRAINT ck_fcr_status CHECK (recovery_status IN ('SOLD', 'PENDING', 'LOST')),
    recovery_status_label NVARCHAR(30)   NOT NULL,
    os_at_write_off       DECIMAL(18,2)  NOT NULL,      -- mẫu số của tỷ lệ thu hồi và LGD
    sale_value            DECIMAL(18,2)  NOT NULL,
    liquidation_cost      DECIMAL(18,2)  NOT NULL,
    net_sale_value        DECIMAL(18,2)  NOT NULL,      -- tiền bán trừ chi phí thanh lý
    cash_after_write_off  DECIMAL(18,2)  NOT NULL,      -- khách tự trả sau ngày xóa nợ (REC-02)
    days_to_liquidate     INT            NULL           -- ngày xóa nợ -> ngày bán; NULL = chưa bán
);
WITH first_wo AS (
    SELECT loan_id, os, ROW_NUMBER() OVER (PARTITION BY loan_id ORDER BY month_date_key) AS rn
    FROM dw.fact_loan_month
    WHERE status_group IN ('WO1', 'WO')
),
paid_after AS (
    SELECT r.loan_id, SUM(p.amount) AS amount      -- giao dịch đảo mang số âm nên tổng là số ròng
    FROM clean.collateral_recovery AS r
    JOIN dw.fact_payment AS p
      ON p.loan_id = r.loan_id AND p.txn_date_key > CONVERT(INT, CONVERT(CHAR(8), r.write_off_date, 112))
    GROUP BY r.loan_id
)
INSERT INTO dw.fact_collateral_recovery
SELECT r.loan_id, l.customer_key, l.branch_key, l.channel_key, l.product_key,
       CONVERT(INT, CONVERT(CHAR(8), r.write_off_date, 112)),
       ISNULL(CONVERT(INT, CONVERT(CHAR(8), r.liquidation_date, 112)), -1),
       CASE l.current_status WHEN 'Write_off_lv1' THEN 'WO1' ELSE 'WO' END,
       r.asset_type, s.code, s.label,
       COALESCE(w.os, l.last_os, 0),
       ISNULL(r.sale_value, 0), ISNULL(r.liquidation_cost, 0),
       ISNULL(r.sale_value, 0) - ISNULL(r.liquidation_cost, 0),
       ISNULL(pa.amount, 0),
       DATEDIFF(DAY, r.write_off_date, r.liquidation_date)
FROM clean.collateral_recovery AS r
JOIN dw.fact_loan AS l ON l.loan_id = r.loan_id
LEFT JOIN first_wo AS w ON w.loan_id = r.loan_id AND w.rn = 1
LEFT JOIN paid_after AS pa ON pa.loan_id = r.loan_id
CROSS APPLY (SELECT CASE WHEN r.liquidation_date IS NOT NULL THEN 'SOLD'
                         WHEN r.outcome LIKE N'Chờ%'           THEN 'PENDING'
                         ELSE 'LOST' END AS code) AS c
CROSS APPLY (SELECT c.code AS code,
                    CASE c.code WHEN 'SOLD' THEN N'Đã thanh lý' WHEN 'PENDING' THEN N'Chờ thanh lý'
                                ELSE N'Không thu hồi được tài sản' END AS label) AS s;
GO

/* ============ 3. fact_agency_case ============
   Cùng định nghĩa với Q4 trong 50_analysis_showcase.sql, đưa lên thành bảng để Power BI dùng:
   AGC-01: tiền thu của một ca = giao dịch PAYMENT trong khoảng [tác động đầu, tác động cuối + 3 ngày].
   AGC-02: phí tính theo fee_model của dim_agency, không hard-code tên agency. Lượt sau khi khách đã trả không tính phí (COL-03).
   fee_model lạ -> agency_fee NULL -> INSERT lỗi NOT NULL: hợp đồng phí mới bắt buộc phải được thêm công thức. */
CREATE TABLE dw.fact_agency_case (
    agency_key             TINYINT        NOT NULL CONSTRAINT fk_fac_agency REFERENCES dw.dim_agency (agency_key),
    loan_id                VARCHAR(12)    NOT NULL,
    branch_key             SMALLINT       NOT NULL CONSTRAINT fk_fac_branch REFERENCES dw.dim_branch (branch_key),
    first_action_date_key  INT            NOT NULL CONSTRAINT fk_fac_first  REFERENCES dw.dim_date (date_key),
    last_action_date_key   INT            NOT NULL CONSTRAINT fk_fac_last   REFERENCES dw.dim_date (date_key),
    actions                INT            NOT NULL,
    billable_actions       INT            NOT NULL,
    collected              DECIMAL(18,2)  NOT NULL,
    agency_fee             DECIMAL(18,2)  NOT NULL,
    is_paid                BIT            NOT NULL,      -- ca có thu được đồng nào không
    CONSTRAINT pk_fact_agency_case PRIMARY KEY (agency_key, loan_id)
);
WITH case_level AS (
    SELECT a.agency_key, a.loan_id, MAX(a.branch_key) AS branch_key,
           MIN(a.action_date_key) AS first_key, MAX(a.action_date_key) AS last_key,
           COUNT(*) AS actions,
           SUM(CASE WHEN a.is_after_paid = 0 THEN 1 ELSE 0 END) AS billable_actions
    FROM dw.fact_collection_action AS a
    GROUP BY a.agency_key, a.loan_id
),
collected AS (
    SELECT c.agency_key, c.loan_id, c.branch_key, c.first_key, c.last_key, c.actions, c.billable_actions,
           ISNULL(SUM(p.amount), 0) AS collected
    FROM case_level AS c
    JOIN dw.dim_date AS dl ON dl.date_key = c.last_key
    LEFT JOIN dw.fact_payment AS p
           ON p.loan_id = c.loan_id AND p.txn_type = 'PAYMENT'
          AND p.txn_date_key BETWEEN c.first_key AND CONVERT(INT, CONVERT(CHAR(8), DATEADD(DAY, 3, dl.full_date), 112))
    GROUP BY c.agency_key, c.loan_id, c.branch_key, c.first_key, c.last_key, c.actions, c.billable_actions
)
INSERT INTO dw.fact_agency_case
SELECT x.agency_key, x.loan_id, x.branch_key, x.first_key, x.last_key, x.actions, x.billable_actions, x.collected,
       CASE g.fee_model WHEN 'PCT_COLLECTED' THEN x.collected * g.fee_value
                        WHEN 'PER_ACTION'    THEN x.billable_actions * g.fee_value END,
       CASE WHEN x.collected > 0 THEN 1 ELSE 0 END
FROM collected AS x
JOIN dw.dim_agency AS g ON g.agency_key = x.agency_key;
GO

DECLARE @n INT;
SELECT @n = COUNT(*) FROM dw.fact_dpd_transition WHERE to_state_key = 8;
EXEC audit.usp_log_issue 'clean.loan_month', 'RR-01_LEFT_TAPE',
     N'Hợp đồng đang trong hạn biến mất khỏi loan tape ở tháng sau mà không có ngày tất toán và không có giao dịch', @n, 'FLAG',
     N'Gộp vào "tất toán" làm tỷ lệ tất toán đẹp giả và giấu một lỗ hổng trích xuất; tách thành trạng thái "Rời tape"';
INSERT INTO audit.run_log (step, rows_out)
SELECT '35_facts_risk', (SELECT COUNT(*) FROM dw.fact_dpd_transition) + (SELECT COUNT(*) FROM dw.fact_collateral_recovery)
                      + (SELECT COUNT(*) FROM dw.fact_agency_case);
SELECT 'fact_dpd_transition' AS fact_table, COUNT(*) AS row_count FROM dw.fact_dpd_transition
UNION ALL SELECT 'fact_collateral_recovery', COUNT(*) FROM dw.fact_collateral_recovery
UNION ALL SELECT 'fact_agency_case', COUNT(*) FROM dw.fact_agency_case;
GO

GO

/* ######################## 40_tests.sql ######################## */
/* =====================================================================
   40_tests.sql   Kiểm thử tự động. Chạy sau mỗi lần build.
   Ba nhóm kiểm thử:
     A. Bảo toàn dòng   : không dòng raw nào biến mất mà không có lý do
     B. Toàn vẹn mô hình: grain đúng, không có khóa "Không rõ" ở nơi không được phép
     C. Đối soát số     : số trong DW khớp một nguồn độc lập (loan tape, số đã kiểm bằng tay)
   Có kiểm thử nào trượt thì THROW: pipeline dừng, số sai không tới được dashboard.
   ===================================================================== */
USE PawnCo;
GO
DROP TABLE IF EXISTS audit.test_result;
CREATE TABLE audit.test_result (
    test_id    INT IDENTITY(1,1) PRIMARY KEY,
    test_group CHAR(1)        NOT NULL,
    test_name  NVARCHAR(120)  NOT NULL,
    expected   DECIMAL(24,6)  NOT NULL,
    actual     DECIMAL(24,6)  NULL,
    tolerance  DECIMAL(24,6)  NOT NULL DEFAULT 0,
    passed     AS CAST(CASE WHEN ABS(actual - expected) <= tolerance THEN 1 ELSE 0 END AS BIT),
    run_at     DATETIME2(0)   NOT NULL DEFAULT SYSDATETIME()
);
GO
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
/* ---------- A. Bảo toàn dòng ---------- */
('A', N'raw.payments = clean.payment + cách ly',
      (SELECT COUNT(*) FROM raw.payments),
      (SELECT COUNT(*) FROM clean.payment) + (SELECT COUNT(*) FROM audit.quarantine WHERE source_table = 'raw.payments'), 0);
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('A', N'clean.payment = dw.fact_payment (JOIN dim không làm rơi dòng)',
      (SELECT COUNT(*) FROM clean.payment), (SELECT COUNT(*) FROM dw.fact_payment), 0);
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('A', N'clean.loan_month = dw.fact_loan_month',
      (SELECT COUNT(*) FROM clean.loan_month), (SELECT COUNT(*) FROM dw.fact_loan_month), 0);
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('A', N'Số hợp đồng trong loan tape = dw.fact_loan',
      (SELECT COUNT(DISTINCT loan_id) FROM clean.loan_tape), (SELECT COUNT(*) FROM dw.fact_loan), 0);
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('A', N'clean.collection_action = dw.fact_collection_action',
      (SELECT COUNT(*) FROM clean.collection_action), (SELECT COUNT(*) FROM dw.fact_collection_action), 0);
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('A', N'clean.application = dw.fact_application',
      (SELECT COUNT(*) FROM clean.application), (SELECT COUNT(*) FROM dw.fact_application), 0);
/* ---------- B. Toàn vẹn mô hình ---------- */
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('B', N'fact_loan_month không có chi nhánh "Không rõ"',
      0, (SELECT COUNT(*) FROM dw.fact_loan_month WHERE branch_key = -1), 0);
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('B', N'fact_loan_month không có khách "Không rõ"',
      0, (SELECT COUNT(*) FROM dw.fact_loan_month WHERE customer_key = -1), 0);
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('B', N'Mỗi hợp đồng có tối đa 1 dòng mỗi tháng (grain)',
      0, (SELECT COUNT(*) FROM (SELECT month_date_key, loan_id FROM dw.fact_loan_month
                                GROUP BY month_date_key, loan_id HAVING COUNT(*) > 1) d), 0);
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('B', N'fact_loan_month có đủ 22 tháng liên tục 01/2025 → 10/2026',
      22, (SELECT COUNT(DISTINCT month_date_key) FROM dw.fact_loan_month), 0);
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('B', N'Mọi giao dịch REVERSAL trỏ về một giao dịch có trong fact',
      0, (SELECT COUNT(*) FROM dw.fact_payment r WHERE r.txn_type = 'REVERSAL'
          AND NOT EXISTS (SELECT 1 FROM clean.payment p WHERE p.txn_id = (SELECT ref_txn_id FROM clean.payment x WHERE x.txn_id = r.txn_id))), 0);
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('B', N'Cặp giao dịch gốc + đảo triệt tiêu nhau (tổng = 0)',
      0, (SELECT SUM(amount) FROM dw.fact_payment WHERE is_reversed = 1 OR txn_type = 'REVERSAL'), 0.01);
/* ---------- C. Đối soát số ---------- */
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('C', N'Dư nợ ACTIVE 31/10/2026 = 91.882.912.059 (số neo)',
      91882912059, (SELECT SUM(os) FROM dw.fact_loan_month WHERE month_date_key = 20261031 AND status_group = 'ACTIVE'), 0.5);
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('C', N'Dư nợ DW = dư nợ loan tape cùng ngày (nguồn độc lập)',
      (SELECT SUM(os) FROM clean.loan_tape WHERE snapshot_date = '2026-10-31' AND loan_status IN ('Disbursed', 'Pending_terminated')),
      (SELECT SUM(os) FROM dw.fact_loan_month WHERE month_date_key = 20261031 AND status_group = 'ACTIVE'), 0.5);
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('C', N'Tổng dư nợ theo chi nhánh = tổng toàn công ty',
      (SELECT SUM(os) FROM dw.fact_loan_month WHERE month_date_key = 20261031),
      (SELECT SUM(x.os) FROM (SELECT b.branch_name, SUM(f.os) AS os FROM dw.fact_loan_month f
                              JOIN dw.dim_branch b ON b.branch_key = f.branch_key
                              WHERE f.month_date_key = 20261031 GROUP BY b.branch_name) x), 0.5);
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('C', N'PAR30 tháng 10/2026 = 8,45%',
      0.0845, (SELECT ROUND(SUM(CASE WHEN f.dpd > 30 THEN f.os ELSE 0 END) / SUM(f.os), 4)
               FROM dw.fact_loan_month f WHERE f.month_date_key = 20261031 AND f.status_group = 'ACTIVE'), 0);
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('C', N'Gốc đã trả = dư nợ ban đầu − dư nợ còn lại: số HĐ lệch ≥ 1 đồng',
      0, (SELECT COUNT(*) FROM dw.fact_loan l
          LEFT JOIN (SELECT loan_id, SUM(principal) AS paid FROM dw.fact_payment WHERE txn_date_key <= 20261031 GROUP BY loan_id) p
                 ON p.loan_id = l.loan_id
          WHERE l.last_snapshot_date = '2026-10-31' AND ABS(l.original_balance - l.last_os - ISNULL(p.paid, 0)) >= 1), 0);
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('C', N'Không có bước nhảy PAR30 ở tháng chuyển hệ thống (|06/2026 − 05/2026| < 1 điểm %)',
      0, (SELECT CASE WHEN ABS(MAX(CASE WHEN month_date_key = 20260630 THEN par END)
                             - MAX(CASE WHEN month_date_key = 20260531 THEN par END)) < 0.01 THEN 0 ELSE 1 END
          FROM (SELECT month_date_key, SUM(CASE WHEN dpd > 30 THEN os ELSE 0 END) / SUM(os) AS par
                FROM dw.fact_loan_month WHERE status_group = 'ACTIVE' AND month_date_key IN (20260531, 20260630)
                GROUP BY month_date_key) x), 0);
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('C', N'Tỷ lệ duyệt 2026 = 77,4%',
      0.774, (SELECT ROUND(SUM(a.is_approved) * 1.0 / SUM(a.is_decided), 3) FROM dw.fact_application a
              WHERE a.created_date_key BETWEEN 20260101 AND 20261231), 0);
/* ---------- Các fact rủi ro và thu hồi (35_facts_risk.sql) ---------- */
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('A', N'fact_dpd_transition = số dòng fact_loan_month trừ tháng chốt cuối (mỗi dòng đầu kỳ có đúng 1 điểm đến)',
      (SELECT COUNT(*) FROM dw.fact_loan_month WHERE month_date_key < (SELECT MAX(month_date_key) FROM dw.fact_loan_month)),
      (SELECT COUNT(*) FROM dw.fact_dpd_transition), 0);
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('A', N'fact_collateral_recovery = số hợp đồng đang ở trạng thái xóa nợ',
      (SELECT COUNT(*) FROM dw.fact_loan WHERE current_status IN ('Write_off', 'Write_off_lv1')),
      (SELECT COUNT(*) FROM dw.fact_collateral_recovery), 0);
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('A', N'fact_agency_case = số cặp agency × hợp đồng trong fact_collection_action',
      (SELECT COUNT(*) FROM (SELECT DISTINCT agency_key, loan_id FROM dw.fact_collection_action) x),
      (SELECT COUNT(*) FROM dw.fact_agency_case), 0);
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('B', N'Hợp đồng "Rời tape" không có giao dịch nào trong tháng rời (nếu có thì đã tất toán, phân loại sai)',
      0, (SELECT COUNT(*) FROM dw.fact_dpd_transition t
          WHERE t.to_state_key = 8
            AND EXISTS (SELECT 1 FROM dw.fact_payment p WHERE p.loan_id = t.loan_id
                        AND p.txn_date_key > t.from_month_date_key AND p.txn_date_key <= t.month_date_key)), 0);
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('C', N'Roll rate DPD 1-30 → 31-60 (07–10/2026) từ fact = tự nối fact_loan_month trực tiếp',
      (SELECT ROUND(AVG(CASE WHEN n.dpd_bucket_key = 2 AND n.status_group = 'ACTIVE' THEN 1.0 ELSE 0 END), 6)
       FROM dw.fact_loan_month c
       JOIN dw.dim_date d ON d.date_key = c.month_date_key
       LEFT JOIN dw.fact_loan_month n
              ON n.loan_id = c.loan_id
             AND n.month_date_key = CONVERT(INT, CONVERT(CHAR(8), EOMONTH(DATEADD(MONTH, 1, d.full_date)), 112))
       WHERE c.status_group = 'ACTIVE' AND c.dpd_bucket_key = 1 AND c.month_date_key BETWEEN 20260630 AND 20260930),
      (SELECT ROUND(AVG(CASE WHEN to_state_key = 2 THEN 1.0 ELSE 0 END), 6) FROM dw.fact_dpd_transition
       WHERE from_state_key = 1 AND month_date_key BETWEEN 20260731 AND 20261031), 0);
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('C', N'Tổng tiền bán tài sản trong DW = clean.collateral_recovery',
      (SELECT SUM(sale_value) FROM clean.collateral_recovery), (SELECT SUM(sale_value) FROM dw.fact_collateral_recovery), 0.5);
INSERT INTO audit.test_result (test_group, test_name, expected, actual, tolerance) VALUES
('C', N'Chi phí trên mỗi đồng thu của agency B = 0,10 (khớp Q4 trong 50_analysis_showcase.sql)',
      0.10, (SELECT ROUND(SUM(c.agency_fee) / SUM(c.collected), 2) FROM dw.fact_agency_case c
             JOIN dw.dim_agency g ON g.agency_key = c.agency_key WHERE g.agency_code = 'B'), 0);
GO
SELECT test_group, test_name, expected, actual, passed FROM audit.test_result ORDER BY test_id;
DECLARE @failed INT = (SELECT COUNT(*) FROM audit.test_result WHERE passed = 0);
IF @failed > 0
BEGIN
    DECLARE @msg NVARCHAR(200) = CONCAT(N'DỪNG: ', @failed, N' kiểm thử không đạt. Xem audit.test_result.');
    THROW 50000, @msg, 1;
END
INSERT INTO audit.run_log (step, rows_out) SELECT '40_tests_passed', COUNT(*) FROM audit.test_result;
GO

GO

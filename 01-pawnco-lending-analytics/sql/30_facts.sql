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

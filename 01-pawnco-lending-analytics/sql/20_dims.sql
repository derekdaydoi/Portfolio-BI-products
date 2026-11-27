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

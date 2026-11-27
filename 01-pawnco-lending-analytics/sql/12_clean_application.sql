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

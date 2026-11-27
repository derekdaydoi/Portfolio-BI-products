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

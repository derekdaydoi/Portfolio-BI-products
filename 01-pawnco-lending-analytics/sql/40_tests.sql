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

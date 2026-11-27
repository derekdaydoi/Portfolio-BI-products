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

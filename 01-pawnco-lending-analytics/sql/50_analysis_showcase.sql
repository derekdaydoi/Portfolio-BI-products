/* =====================================================================
   50_analysis_showcase.sql   Năm câu hỏi nghiệp vụ, trả lời trên mô hình star
   Mỗi câu: câu hỏi của người dùng → kỹ thuật SQL → cách đọc kết quả.
   ===================================================================== */
USE PawnCo;
GO
/* ---------------------------------------------------------------------
   Q1. "Danh mục đang lớn lên hay xấu đi?"
   Kỹ thuật: tổng có điều kiện + LAG để so tháng trước. Dư nợ là số dư (semi-additive):
   chỉ cộng trong cùng một tháng, không bao giờ cộng qua các tháng.
   --------------------------------------------------------------------- */
WITH monthly AS (
    SELECT d.month_label,
           COUNT(*)                                                    AS active_loans,
           SUM(f.os)                                                   AS os,
           SUM(CASE WHEN b.is_par30 = 1 THEN f.os ELSE 0 END)          AS os_par30,
           SUM(CASE WHEN b.is_npl   = 1 THEN f.os ELSE 0 END)          AS os_npl
    FROM dw.fact_loan_month AS f
    JOIN dw.dim_date        AS d ON d.date_key = f.month_date_key
    JOIN dw.dim_dpd_bucket  AS b ON b.dpd_bucket_key = f.dpd_bucket_key
    WHERE f.status_group = 'ACTIVE'
    GROUP BY d.month_label
)
SELECT month_label, active_loans,
       CAST(os / 1e9 AS DECIMAL(10,2))                                       AS os_bn,
       CAST(os / NULLIF(LAG(os) OVER (ORDER BY month_label), 0) - 1 AS DECIMAL(6,4)) AS os_mom,
       CAST(os_par30 / os AS DECIMAL(6,4))                                   AS par30,
       CAST(os_npl / os AS DECIMAL(6,4))                                     AS npl
FROM monthly
ORDER BY month_label;
GO
/* ---------------------------------------------------------------------
   Q2. "Lứa giải ngân nào xấu hơn lứa trước?"  (vintage: tỷ lệ HĐ từng DPD > 30 tại MOB 3/6/9/12)
   Kỹ thuật: mẫu số = toàn bộ HĐ của lứa (fact_loan, không phải chỉ HĐ còn sống),
   ô chưa đủ tuổi phải để trống (NULL), không được hiện 0%.
   --------------------------------------------------------------------- */
DECLARE @as_of DATE = '2026-10-31';
WITH cohort AS (
    SELECT f.cohort_quarter,
           MAX(DATEDIFF(MONTH, DATEFROMPARTS(YEAR(d.full_date), DATEPART(QUARTER, d.full_date) * 3, 1), @as_of)) AS max_mob,
           COUNT(*) AS loans,
           SUM(CASE WHEN f.first_dpd30_mob <= 3  THEN 1 ELSE 0 END) AS bad3,
           SUM(CASE WHEN f.first_dpd30_mob <= 6  THEN 1 ELSE 0 END) AS bad6,
           SUM(CASE WHEN f.first_dpd30_mob <= 9  THEN 1 ELSE 0 END) AS bad9,
           SUM(CASE WHEN f.first_dpd30_mob <= 12 THEN 1 ELSE 0 END) AS bad12
    FROM dw.fact_loan AS f
    JOIN dw.dim_date  AS d ON d.date_key = f.disbursed_date_key
    WHERE d.full_date >= '2025-01-01' AND d.full_date < '2026-07-01'
    GROUP BY f.cohort_quarter
)
SELECT cohort_quarter, loans,
       CAST(CASE WHEN max_mob >= 3  THEN bad3  * 1.0 / loans END AS DECIMAL(6,4)) AS mob3,
       CAST(CASE WHEN max_mob >= 6  THEN bad6  * 1.0 / loans END AS DECIMAL(6,4)) AS mob6,
       CAST(CASE WHEN max_mob >= 9  THEN bad9  * 1.0 / loans END AS DECIMAL(6,4)) AS mob9,
       CAST(CASE WHEN max_mob >= 12 THEN bad12 * 1.0 / loans END AS DECIMAL(6,4)) AS mob12
FROM cohort
ORDER BY cohort_quarter;
GO
/* ---------------------------------------------------------------------
   Q3. "Nợ đang chảy từ nhóm nào sang nhóm nào?"  (roll rate, 4 cặp tháng gần nhất)
   Kỹ thuật: tự nối fact với chính nó ở tháng kế tiếp; HĐ không còn ở tháng sau = "Thoát"
   (tất toán). Tỷ trọng trong dòng bằng SUM() OVER (PARTITION BY ...).
   --------------------------------------------------------------------- */
WITH cur AS (
    SELECT f.month_date_key, d.full_date, f.loan_id, f.dpd_bucket_key, f.os
    FROM dw.fact_loan_month f JOIN dw.dim_date d ON d.date_key = f.month_date_key
    WHERE f.status_group = 'ACTIVE' AND d.full_date BETWEEN '2026-06-30' AND '2026-09-30'
),
moved AS (
    SELECT c.dpd_bucket_key AS from_key,
           CASE WHEN n.loan_id IS NULL THEN N'9. Thoát (tất toán)'
                WHEN n.status_group <> 'ACTIVE' THEN N'8. Xóa nợ'
                ELSE b.bucket_label END AS to_bucket
    FROM cur c
    LEFT JOIN dw.fact_loan_month n
           ON n.loan_id = c.loan_id
          AND n.month_date_key = CONVERT(INT, CONVERT(CHAR(8), EOMONTH(DATEADD(MONTH, 1, c.full_date)), 112))
    LEFT JOIN dw.dim_dpd_bucket b ON b.dpd_bucket_key = n.dpd_bucket_key
)
SELECT fb.bucket_label AS from_bucket, m.to_bucket, COUNT(*) AS loans,
       CAST(COUNT(*) * 1.0 / SUM(COUNT(*)) OVER (PARTITION BY fb.bucket_label) AS DECIMAL(6,4)) AS roll_rate
FROM moved m JOIN dw.dim_dpd_bucket fb ON fb.dpd_bucket_key = m.from_key
GROUP BY fb.bucket_label, m.to_bucket
ORDER BY fb.bucket_label, m.to_bucket;
GO
/* ---------------------------------------------------------------------
   Q4. "Agency nào thu hồi rẻ nhất trên mỗi đồng thu về?"
   Kỹ thuật: phí mỗi agency tính theo công thức khác nhau (theo % tiền thu hoặc theo số lần tác động):
   đưa công thức vào CASE theo fee_model của dim_agency, không hard-code tên agency.
   Tiền thu = thanh toán trong khoảng [tác động đầu, tác động cuối + 3 ngày].
   --------------------------------------------------------------------- */
WITH case_level AS (
    SELECT a.agency_key, a.loan_id,
           MIN(d.full_date) AS first_action, MAX(d.full_date) AS last_action,
           COUNT(*) AS actions,
           SUM(CASE WHEN a.is_after_paid = 0 THEN 1 ELSE 0 END) AS billable_actions
    FROM dw.fact_collection_action a JOIN dw.dim_date d ON d.date_key = a.action_date_key
    GROUP BY a.agency_key, a.loan_id
),
collected AS (
    SELECT c.agency_key, c.loan_id, c.actions, c.billable_actions,
           ISNULL(SUM(p.amount), 0) AS collected
    FROM case_level c
    LEFT JOIN dw.fact_payment p
           ON p.loan_id = c.loan_id AND p.txn_type = 'PAYMENT'
          AND p.txn_date_key BETWEEN CONVERT(INT, CONVERT(CHAR(8), c.first_action, 112))
                                 AND CONVERT(INT, CONVERT(CHAR(8), DATEADD(DAY, 3, c.last_action), 112))
    GROUP BY c.agency_key, c.loan_id, c.actions, c.billable_actions
)
SELECT g.agency_code, g.fee_model, COUNT(*) AS cases,
       CAST(AVG(CASE WHEN x.collected > 0 THEN 1.0 ELSE 0 END) AS DECIMAL(6,4))       AS case_paid_rate,
       SUM(x.collected)                                                                AS collected,
       SUM(CASE g.fee_model WHEN 'PCT_COLLECTED' THEN x.collected * g.fee_value
                            WHEN 'PER_ACTION'    THEN x.billable_actions * g.fee_value END) AS fee,
       CAST(SUM(CASE g.fee_model WHEN 'PCT_COLLECTED' THEN x.collected * g.fee_value
                                 WHEN 'PER_ACTION'    THEN x.billable_actions * g.fee_value END)
            / NULLIF(SUM(x.collected), 0) AS DECIMAL(6,4))                              AS cost_per_dong
FROM collected x JOIN dw.dim_agency g ON g.agency_key = x.agency_key
GROUP BY g.agency_code, g.fee_model
ORDER BY cost_per_dong;
GO
/* ---------------------------------------------------------------------
   Q5. "SMS mời vay lại có thật sự hiệu quả?"  (uplift + khoảng tin cậy 95%)
   Kỹ thuật: so sánh hai tỷ lệ, sai số chuẩn sqrt(p(1-p)/n) mỗi nhóm.
   Khoảng tin cậy chứa 0 nghĩa là chưa đủ bằng chứng, dù uplift dương.
   --------------------------------------------------------------------- */
WITH g AS (
    SELECT SUM(CASE WHEN grp = 'T' THEN 1 ELSE 0 END)                       AS n_t,
           SUM(CASE WHEN grp = 'C' THEN 1 ELSE 0 END)                       AS n_c,
           AVG(CASE WHEN grp = 'T' THEN converted_60d * 1.0 END)            AS p_t,
           AVG(CASE WHEN grp = 'C' THEN converted_60d * 1.0 END)            AS p_c,
           SUM(CASE WHEN is_contaminated = 1 THEN 1 ELSE 0 END)             AS contaminated
    FROM dw.fact_campaign_member
)
SELECT n_t, n_c, contaminated,
       CAST(p_t AS DECIMAL(6,4)) AS p_t, CAST(p_c AS DECIMAL(6,4)) AS p_c,
       CAST(p_t - p_c AS DECIMAL(6,4)) AS uplift,
       CAST(p_t - p_c - 1.96 * SQRT(p_t * (1 - p_t) / n_t + p_c * (1 - p_c) / n_c) AS DECIMAL(6,4)) AS ci_low,
       CAST(p_t - p_c + 1.96 * SQRT(p_t * (1 - p_t) / n_t + p_c * (1 - p_c) / n_c) AS DECIMAL(6,4)) AS ci_high
FROM g;
GO

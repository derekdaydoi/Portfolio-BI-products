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

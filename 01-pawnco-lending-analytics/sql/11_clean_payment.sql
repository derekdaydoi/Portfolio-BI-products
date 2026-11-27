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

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

/* =====================================================================
   00_schemas.sql
   Tạo 3 schema của warehouse, tách hẳn khỏi raw:
     clean : dữ liệu đã làm sạch, đúng kiểu, đúng khóa (1 nguồn = 1 bảng)
     dw    : mô hình star cho báo cáo (dim_*, fact_*)
     audit : nhật ký chất lượng, dòng bị cách ly, nhật ký chạy
   Idempotent: chạy lại bao nhiêu lần cũng cho cùng kết quả.
   ===================================================================== */
USE PawnCo;
GO
IF SCHEMA_ID(N'clean') IS NULL EXEC (N'CREATE SCHEMA clean');
IF SCHEMA_ID(N'dw')    IS NULL EXEC (N'CREATE SCHEMA dw');
IF SCHEMA_ID(N'audit') IS NULL EXEC (N'CREATE SCHEMA audit');
GO

/* Nhật ký chất lượng: mỗi quy tắc làm sạch = 1 dòng, có số dòng bị ảnh hưởng */
IF OBJECT_ID(N'audit.dq_issue') IS NULL
CREATE TABLE audit.dq_issue (
    issue_id       INT IDENTITY(1,1) CONSTRAINT pk_dq_issue PRIMARY KEY,
    source_table   SYSNAME        NOT NULL,
    rule_code      VARCHAR(40)    NOT NULL,
    description    NVARCHAR(300)  NOT NULL,
    rows_affected  INT            NOT NULL,
    action_taken   VARCHAR(12)    NOT NULL
        CONSTRAINT ck_dq_issue_action CHECK (action_taken IN ('FIX', 'DEDUP', 'QUARANTINE', 'FLAG', 'MAP')),
    kpi_impact     NVARCHAR(300)  NULL,
    logged_at      DATETIME2(0)   NOT NULL CONSTRAINT df_dq_issue_at DEFAULT SYSDATETIME(),
    CONSTRAINT uq_dq_issue UNIQUE (source_table, rule_code)
);
GO

/* Kho cách ly chung: giữ nguyên dòng gốc dạng JSON để truy vết, không xóa mất */
IF OBJECT_ID(N'audit.quarantine') IS NULL
CREATE TABLE audit.quarantine (
    quarantine_id  BIGINT IDENTITY(1,1) CONSTRAINT pk_quarantine PRIMARY KEY,
    source_table   SYSNAME        NOT NULL,
    source_key     NVARCHAR(100)  NULL,
    reason         VARCHAR(40)    NOT NULL,
    payload        NVARCHAR(MAX)  NOT NULL CONSTRAINT ck_quarantine_json CHECK (ISJSON(payload) = 1),
    logged_at      DATETIME2(0)   NOT NULL CONSTRAINT df_quarantine_at DEFAULT SYSDATETIME()
);
GO

/* Nhật ký chạy từng bước */
IF OBJECT_ID(N'audit.run_log') IS NULL
CREATE TABLE audit.run_log (
    run_id        INT IDENTITY(1,1) CONSTRAINT pk_run_log PRIMARY KEY,
    step          VARCHAR(60)   NOT NULL,
    rows_out      INT           NULL,
    finished_at   DATETIME2(0)  NOT NULL CONSTRAINT df_run_log_at DEFAULT SYSDATETIME()
);
GO

/* Ghi (hoặc ghi đè) một quy tắc vào nhật ký. MERGE theo (bảng, mã quy tắc) để chạy lại không nhân dòng. */
CREATE OR ALTER PROCEDURE audit.usp_log_issue
    @source_table SYSNAME, @rule_code VARCHAR(40), @description NVARCHAR(300),
    @rows_affected INT, @action_taken VARCHAR(12), @kpi_impact NVARCHAR(300) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    MERGE audit.dq_issue AS t
    USING (SELECT @source_table AS source_table, @rule_code AS rule_code) AS s
       ON t.source_table = s.source_table AND t.rule_code = s.rule_code
    WHEN MATCHED THEN UPDATE SET description = @description, rows_affected = @rows_affected,
                                 action_taken = @action_taken, kpi_impact = @kpi_impact, logged_at = SYSDATETIME()
    WHEN NOT MATCHED THEN INSERT (source_table, rule_code, description, rows_affected, action_taken, kpi_impact)
                          VALUES (@source_table, @rule_code, @description, @rows_affected, @action_taken, @kpi_impact);
END;
GO

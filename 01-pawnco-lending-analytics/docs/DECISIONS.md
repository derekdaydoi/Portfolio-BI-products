# Nhật ký quyết định

Tài liệu này ghi lại **vì sao** warehouse được dựng như hiện tại. Mỗi lỗi dữ liệu đi theo cùng một khung:
**Phát hiện → Định lượng → Xử lý → Vì sao không làm cách khác → Tác động nếu bỏ qua.**
Số dòng trong tài liệu lấy từ `audit.dq_issue` sau lần build gần nhất.

## 1. Năm nguyên tắc

| # | Nguyên tắc | Thể hiện trong code |
|---|---|---|
| 1 | **Không dòng nào biến mất im lặng.** Mỗi dòng raw hoặc vào `clean`, hoặc vào `audit.quarantine` kèm lý do. | Kiểm thử nhóm A: `raw = clean + cách ly` |
| 2 | **Sửa ở một chỗ, dùng ở mọi nơi.** Quy tắc nghiệp vụ nằm ở lớp `clean`/`dim`, không rải trong từng báo cáo. | Ngưỡng DPD nằm ở `dim_dpd_bucket`, không viết `CASE WHEN dpd > 30` khắp nơi |
| 3 | **Ràng buộc thay cho niềm tin.** Grain được bảo vệ bằng PRIMARY KEY, quan hệ bằng FOREIGN KEY, giá trị bằng CHECK. | Nạp sai là lỗi ngay, không đợi tới khi số trên dashboard lệch |
| 4 | **Đúng là phải chứng minh được.** Mỗi lần build đều đối soát với một nguồn độc lập. | `40_tests.sql`: 19 kiểm thử, trượt một là dừng |
| 5 | **Chạy lại không hỏng.** Mọi script idempotent: chạy 1 lần hay 10 lần cho cùng kết quả. | `DROP ... IF EXISTS`, nhật ký ghi bằng `MERGE` |

## 2. Kiến trúc ba lớp

```
raw (NVARCHAR, nguyên trạng)  →  clean (đúng kiểu, đúng khóa, 1 nguồn = 1 bảng)  →  dw (star schema cho báo cáo)
                                         ↘ audit (nhật ký lỗi, dòng cách ly, kết quả kiểm thử)
```

- **raw để mọi cột là chữ**: nạp file không bao giờ hỏng vì một giá trị sai định dạng. Việc ép kiểu là quyết định có chủ đích ở lớp sau.
- **clean tách khỏi dw**: nếu mai đổi công cụ báo cáo hoặc đổi mô hình, lớp clean vẫn dùng lại được.
- **Schema riêng (`clean`, `dw`, `audit`)**: phân quyền theo schema; người dùng báo cáo chỉ cần quyền đọc `dw`.

## 3. Lỗi dữ liệu và cách xử lý

### Loan tape (`raw.loan_tape`, 134.668 dòng, 5 kỳ chốt)

| Mã | Phát hiện | Số dòng | Xử lý | Vì sao |
|---|---|---|---|---|
| LT-01 | `MIN(dpd) < 0`: khách trả trước hạn, nguồn ghi số ngày còn lại dạng âm | 16.397 | FIX: quy về 0 | DPD âm làm lệch mọi phép so sánh `dpd <= k` và giá trị trung bình. Ý nghĩa nghiệp vụ của DPD âm là "không quá hạn" |
| LT-02 | `COUNT(DISTINCT branch_name)` theo hợp đồng > 1: hợp đồng đổi chi nhánh/kênh giữa các kỳ | 308 HĐ | FLAG: dùng giá trị mới nhất (SCD loại 1) | Nếu lấy theo từng kỳ, một hợp đồng thuộc 2 chi nhánh và tổng theo chi nhánh không còn bằng tổng công ty |
| LT-03 | Kênh khách hàng trống | 404 HĐ | MAP: lấy giá trị **khác NULL** mới nhất; còn trống thì về dòng "Không rõ" (130 HĐ) | Lấy "giá trị mới nhất" thuần túy sẽ ghi đè kênh đã biết bằng NULL |
| LT-04 | Phát hiện khi tính LTV: `MAX(amount / collateral_value)` = 555.555 (khoản vay 10 triệu, tài sản ghi 18 đồng) | 407 HĐ | FLAG: LTV = NULL khi giá trị tài sản < 1 triệu hoặc trống | Một dòng lỗi đơn vị đủ làm LTV trung bình toàn danh mục vô nghĩa. Không tự đoán đơn vị (nhân 1 triệu?) vì không có căn cứ |

### Giao dịch thanh toán (`raw.payments`, 157.339 dòng)

Phát hiện ban đầu: tổng tiền gốc thu **không khớp** mức giảm dư nợ trong loan tape. Truy ngược ra 6 lỗi:

| Mã | Phát hiện | Số dòng | Xử lý | Vì sao không làm cách khác |
|---|---|---|---|---|
| PAY-01 | `GROUP BY TXN_ID HAVING COUNT(*) > 1`: cổng thanh toán retry | 1.292 | DEDUP bằng `ROW_NUMBER()`, bản thừa vào cách ly | Bản trùng giống hệt nhau nên `DISTINCT` cũng chạy được, nhưng nó xóa bản thừa không để lại dấu vết. `ROW_NUMBER()` giữ được bản thừa để đếm và cách ly, và vẫn đúng nếu sau này bản trùng lệch nhau ở một cột |
| PAY-02 | Profiling `TXN_TIME` theo `PAY_CHANNEL`: ví điện tử ghi `dd/mm/yyyy` | 23.564 | FIX: chọn style ép kiểu **theo nguồn** (103 hay 120) | Một style cho tất cả: 23.564 dòng ra NULL. `COALESCE` nhiều style chạy được nhưng che mất nguồn gốc lỗi, và sai hẳn nếu có nguồn ghi `mm/dd`. Quy tắc theo nguồn thì giải thích được |
| PAY-03 | `AMOUNT` có dấu phân cách nghìn (`1,080,000`) | 47.464 | FIX: bỏ dấu rồi ép kiểu | Ép kiểu trực tiếp ra NULL, giao dịch biến khỏi tổng mà không báo lỗi |
| PAY-04 | `STATUS = 'FAILED'` | 1.571 | QUARANTINE | Không có tiền thật vào tài khoản |
| PAY-05 | `NOT EXISTS` trong loan tape: mã `HD-9xxxxxx`, số tiền 1.000–10.000đ | 37 | QUARANTINE, báo IT | Đặc điểm giống giao dịch test chạy trên môi trường thật, không phải lỗi gõ mã |
| PAY-06 | `TXN_TYPE = 'REVERSAL'` có `REF_TXN_ID` | 659 cặp | FLAG `is_reversed` trên giao dịch gốc, giữ cả hai dòng | Xóa cặp giao dịch làm mất dấu vết kiểm toán. Giữ cả hai thì tổng tự triệt tiêu (kiểm thử B6) |

Kết quả: **27.750/27.750 hợp đồng** khớp `gốc đã trả = dư nợ ban đầu − dư nợ còn lại` (kiểm thử C5).

### Hồ sơ vay (`raw.applications`)

| Mã | Phát hiện | Số dòng | Xử lý |
|---|---|---|---|
| APP-01 | Trùng nguyên dòng do export | 274 | DEDUP theo `APP_ID` |
| APP-02 | Profiling định dạng `CREATED_AT` theo `SUBMIT_DEVICE`: chỉ TABLET (máy tính bảng ở chi nhánh) nhập `dd/mm/yyyy` | 4.974 | FIX: chọn style theo thiết bị |
| APP-03 | `branch 7`, `Branch 07`, `BRANCH 7 ` | 3.298 | FIX: tách số rồi dựng lại `Branch N` |
| APP-04 | Kênh viết hoa hoặc mất dấu cách (`CH-Khách cá nhân`) | 1.374 | MAP: so khớp trên khóa đã bỏ khoảng trắng + viết hoa, trả về tên chuẩn lấy từ loan tape |

Định nghĩa tỷ lệ duyệt: `APPROVED / (APPROVED + REJECTED)`. Hồ sơ khách tự hủy (CANCELLED) không vào mẫu số, vì đó không phải quyết định của bộ phận thẩm định. Fact có sẵn hai cột `is_approved`, `is_decided` để không ai phải nhớ định nghĩa này.

### Thu hồi nợ (3 agency, 3 file)

| Mã | Phát hiện | Số dòng | Xử lý |
|---|---|---|---|
| COL-01 | File tháng của agency B chồng lấn | 2.531 | DEDUP |
| COL-02 | Ba bộ mã kết quả (Anh, Việt, viết tắt), ba định dạng ngày | 236.198 | MAP qua bảng ánh xạ có PRIMARY KEY |
| COL-03 | Tác động trong 30 ngày sau khi khách đã trả | 193 | FLAG `is_after_paid`, không tính phí |
| COL-04 | Mã chưa có trong bảng ánh xạ | 0 | LEFT JOIN + cách ly |

Hai chi tiết đáng chú ý:
- **Bảng ánh xạ phải có khóa.** Collation của database không phân biệt hoa thường, nên `'CALL'` và `'Call'` là một. Thiếu PRIMARY KEY, một dòng ánh xạ thừa nhân đôi số tác động khi JOIN (fan-out) mà không có lỗi nào.
- **COL-04 bằng 0 nhưng vẫn giữ.** Đây là cầu chì cho tương lai: khi agency đổi hệ thống và gửi mã mới, `INNER JOIN` sẽ làm mất dòng im lặng, còn thiết kế này đẩy chúng vào cách ly để có người nhìn thấy.

### Ghép hệ thống cũ (`raw.snapshots_legacy`) với hệ thống mới

Đây là phần dễ sai nhất. 22 tháng dư nợ = 17 tháng hệ thống cũ + 5 tháng hệ thống mới.

| Mã | Phát hiện | Số dòng | Xử lý |
|---|---|---|---|
| LM-01 | Hai hệ thống cùng có tháng 06/2026 trở đi | 7.279 | Hệ thống mới thắng; bỏ dòng legacy từ 06/2026 |
| LM-02 | So từng hợp đồng trên tháng chồng lấn: cả 3.793 cặp đang quá hạn đều lệch đúng 1 ngày (legacy lớn hơn) | 59.807 | FIX: trừ 1 khi DPD > 0 |
| LM-03 | `BR_CODE = PGD047` không có trong bảng ánh xạ | 364 | Chi nhánh lấy theo hợp đồng, không theo mã của từng tháng |

LM-02 chỉ phát hiện được nhờ **đối chiếu trên tháng chồng lấn trước khi ghép**. Nếu bỏ qua, PAR30 có bước nhảy giả đúng tháng chuyển hệ thống. Kiểm thử C6 canh đúng lỗi này.

### Chiến dịch SMS (`raw.campaign_reborrow`)

| Mã | Phát hiện | Số dòng | Xử lý |
|---|---|---|---|
| CMP-01 | Khách xuất hai lần | 19 | DEDUP |
| CMP-02 | Nhãn nhóm có 6 kiểu viết | 2.073 | FIX về `T` / `C` |
| CMP-03 | Khách nhóm đối chứng vẫn nhận được SMS (contamination) | 32 | FLAG, **giữ nguyên nhóm** |

CMP-03 giữ nguyên nhóm theo nguyên tắc intention-to-treat: đo theo nhóm được **phân công**, không theo nhóm thực nhận. Đổi nhóm sau khi thí nghiệm đã chạy làm mất tính ngẫu nhiên. Cột `is_contaminated` cho phép chạy thêm phân tích nhạy (bỏ 32 khách này) để xem kết luận có đổi không.

## 4. Quyết định mô hình (lớp dw)

| Mã | Quyết định | Lý do | Phương án bị loại |
|---|---|---|---|
| DW-01 | **Star schema**, dim làm phẳng (kênh và nhóm kênh chung một bảng) | Ít JOIN, công cụ BI hiểu tốt nhất, người dùng dễ đọc | Snowflake: tiết kiệm vài KB, đổi lại thêm JOIN ở mọi truy vấn |
| DW-02 | **Khóa thay thế** (số nguyên) cho dim, giữ khóa nghiệp vụ với UNIQUE | JOIN trên số nguyên nhanh; tách khỏi thay đổi của hệ thống nguồn; sẵn sàng cho SCD loại 2 | Dùng thẳng `branch_name`: đổi tên chi nhánh là vỡ lịch sử |
| DW-03 | **Dòng "Không rõ" khóa -1** trong mọi dim | Fact không bao giờ có khóa NULL → INNER JOIN không rơi dòng, tổng theo chiều = tổng công ty | Để NULL: mỗi báo cáo tự nhớ dùng LEFT JOIN, sớm muộn có người quên |
| DW-04 | `date_key` dạng `yyyymmdd` (INT) | Đọc được bằng mắt, sắp xếp đúng, lọc theo khoảng dễ | IDENTITY vô nghĩa: phải JOIN mới biết là ngày nào |
| DW-05 | Ba loại fact khác nhau cho ba loại câu hỏi (xem bảng dưới) | Mỗi loại có luật cộng khác nhau | Một bảng phẳng to: cộng nhầm số dư qua các tháng |
| DW-06 | **FOREIGN KEY** từ fact tới dim | Khóa sai bị chặn ngay lúc nạp | Chỉ kiểm bằng truy vấn: lỗi lọt qua nếu quên chạy |
| DW-07 | **Clustered columnstore** trên `fact_loan_month`, `fact_payment` | Truy vấn báo cáo đọc vài cột trên nhiều dòng: nén theo cột quét nhanh hơn. Với `fact_loan_month`, dung lượng 8,5 MB so với 11,0 MB dạng rowstore | Rowstore + nhiều index phụ: phải đoán trước người dùng lọc cột nào |
| DW-08 | Ngưỡng DPD nằm trong `dim_dpd_bucket` (`is_par30`, `is_npl`) | Đổi định nghĩa một chỗ, mọi báo cáo theo | `CASE WHEN` rải trong từng truy vấn, mỗi người một ngưỡng |
| DW-09 | Thuộc tính hợp đồng tính một lần trong `clean.v_loan_current`, mọi fact dùng chung | Một hợp đồng luôn thuộc đúng một chi nhánh và một kênh ở mọi fact | Mỗi fact tự lấy: dư nợ và tiền thu của cùng hợp đồng nằm ở hai chi nhánh khác nhau |
| DW-10 | SCD loại 1 (ghi đè) cho mọi dim | Đủ cho câu hỏi hiện tại | SCD loại 2 cần khi phải báo cáo theo cơ cấu **tại thời điểm đó** (ví dụ chi nhánh chuyển vùng). Đã ghi ở mục giới hạn |

### Grain và luật cộng của từng fact

| Fact | Loại | Một dòng là | Cộng qua thời gian? |
|---|---|---|---|
| `fact_loan_month` | Periodic snapshot | 1 hợp đồng × 1 tháng chốt | **Không.** Dư nợ là số dư: lấy ngày chốt cuối kỳ |
| `fact_loan` | Accumulating snapshot | 1 hợp đồng, cập nhật theo vòng đời (giải ngân, tất toán, xóa nợ) | Số tiền giải ngân cộng được |
| `fact_payment` | Transaction | 1 giao dịch | Có |
| `fact_application` | Transaction | 1 hồ sơ | Có |
| `fact_collection_action` | Transaction | 1 lần tác động thu hồi | Có |
| `fact_campaign_member` | Factless (có cờ kết quả) | 1 khách × 1 chiến dịch | Đếm |

## 5. Kiểm thử (`40_tests.sql`)

19 kiểm thử chia ba nhóm. Một kiểm thử trượt là `THROW`, build dừng lại.

- **A. Bảo toàn dòng (6):** số dòng mỗi lớp khớp nhau; JOIN với dim không làm rơi dòng.
- **B. Toàn vẹn mô hình (6):** grain không trùng, đủ 22 tháng liên tục, không có khóa "Không rõ" ở nơi không được phép, cặp giao dịch đảo triệt tiêu.
- **C. Đối soát số (7):** dư nợ 31/10/2026 = 91.882.912.059 và khớp loan tape; PAR30 = 8,45%; 27.750 hợp đồng khớp gốc đã trả; không có bước nhảy PAR30 ở tháng chuyển hệ thống; tỷ lệ duyệt 2026 = 77,4%.

Nhóm C quan trọng nhất: nhóm A và B chứng minh pipeline **không làm mất** gì, còn nhóm C chứng minh số **đúng nghĩa nghiệp vụ**.

## 6. Giới hạn và bước tiếp theo

- **Nạp lại toàn bộ** mỗi lần chạy (khoảng 1 phút). Dữ liệu lớn hơn nhiều lần thì chuyển sang nạp tăng dần (incremental) theo `snapshot_date` / `txn_date`.
- **SCD loại 1.** Chưa giữ lịch sử thuộc tính.
- **Chưa phân vùng (partition)** `fact_loan_month` theo tháng. Chưa cần ở 163 nghìn dòng.
- **LT-04** cần xác nhận với bộ phận định giá: đơn vị của `collateral_value` ở 407 hợp đồng.

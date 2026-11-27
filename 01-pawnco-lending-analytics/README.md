# PawnCo · Phân tích danh mục cho vay cầm đồ

**Từ dữ liệu thô đến quyết định: SQL warehouse → Power BI semantic model → dashboard 7 trang cho Ban điều hành.**

> Tác giả: **Nguyễn Thái Hoàng** · Vai trò: Data / BI Analyst (làm một mình từ đầu đến cuối)
> Công cụ: SQL Server · T-SQL · Power BI (PBIP/TMDL, DAX, PBIR) · Dữ liệu mô phỏng, không phải số thật của tổ chức nào.

![Tổng quan danh mục](images/page1.png)

| Xem nhanh | |
|---|---|
| Dashboard (PDF, 7 trang) | [dashboard/PawnCo Analysis.pdf](dashboard/PawnCo%20Analysis.pdf) |
| Toàn bộ ảnh các trang | [images/](images/) |
| SQL warehouse (26 kiểm thử) | [sql/](sql/) |
| Model Power BI dạng chữ (198 measure) | [powerbi/](powerbi/) |
| Nhật ký quyết định làm sạch | [docs/DECISIONS.md](docs/DECISIONS.md) |

---

## TL;DR

- **Câu hỏi của lãnh đạo:** danh mục tăng 68% trong một năm. Tăng như vậy có an toàn và có lãi không, và tiền đang rò rỉ ở đâu?
- **Câu trả lời:** có lãi. Lợi suất sau rủi ro khoảng **28%/năm**, nhưng nợ xấu hình thành rất sớm: **hơn một nửa hợp đồng quá hạn 1-30 ngày trượt xuống 31-60 ngay tháng sau**, và gần như không quay lại.
- **Ba quyết định đề xuất:**
  1. Dồn lực đòi nợ vào 30 ngày đầu.
  2. Đổi hợp đồng phí của agency C, hiện đắt gấp 6,7 lần agency B trên mỗi đồng thu về.
  3. Chưa mở rộng SMS mời vay lại, vì kết quả A/B chưa đủ ý nghĩa thống kê.

---

## 1. Bối cảnh và đề bài

PawnCo là một công ty cho vay cầm cố xe máy và ô tô, khoảng 55 chi nhánh. Dữ liệu đến từ **25 file nguồn của 5 hệ thống**, tổng 743 nghìn dòng:
- loan tape (snapshot danh mục cuối tháng);
- giao dịch thanh toán;
- hồ sơ vay;
- log của 3 agency đòi nợ;
- hệ thống cũ chạy song song 18 tháng;
- một thí nghiệm SMS.

Người hỏi là Ban điều hành: CEO, Giám đốc Rủi ro, Trưởng phòng Thu hồi. Mỗi người có một nỗi đau riêng:

| Người hỏi | Pain point | Câu hỏi cụ thể |
|---|---|---|
| CEO | Tăng trưởng nhanh nhưng không biết có "mua tăng trưởng bằng rủi ro" không | Dư nợ tăng nhờ đâu? Lợi nhuận sau rủi ro còn bao nhiêu? |
| Giám đốc Rủi ro | PAR30 chỉ là ảnh chụp một thời điểm, không cho biết nợ xấu sinh ra ở đâu | Nới chính sách duyệt có làm lứa mới xấu đi không? Nợ trượt nhóm nhanh cỡ nào? |
| Trưởng phòng Thu hồi | Trả phí cho 3 agency nhưng không biết agency nào đáng tiền | Chi phí trên mỗi đồng thu về của từng agency? Bán tài sản thu lại được bao nhiêu? |
| Marketing | Đã chạy SMS mời vay lại, muốn mở rộng | SMS có thật sự tạo ra khách vay lại không? |

## 2. Cách tôi xử lý khi nhận một đề bài

1. **Làm rõ câu hỏi trước khi chạm vào dữ liệu.** Tôi viết lại mỗi yêu cầu thành một câu hỏi kinh doanh có người chịu trách nhiệm và có quyết định đi kèm. Ví dụ: "dashboard rủi ro" được viết lại thành "Giám đốc Rủi ro cần biết có nên giữ chính sách duyệt mới không".
2. **Tách vấn đề theo MECE.** Mỗi nhánh của cây vấn đề phải trả lời được bằng một nhóm chỉ số; không có hai nhánh chồng lên nhau.
3. **Khóa định nghĩa chỉ số với người dùng.** Thống nhất mẫu số, thời điểm đo và trường hợp loại trừ trước khi viết DAX. Phần lớn tranh cãi về số liệu đến từ định nghĩa, không phải từ code.
4. **Profiling và làm sạch có nhật ký.** Mỗi lỗi dữ liệu được ghi vào `audit.dq_issue`: số dòng ảnh hưởng, cách xử lý, tác động lên KPI nếu bỏ qua.
5. **Đối soát bằng nguồn độc lập.** Không đưa số lên dashboard khi chưa khớp với một nguồn thứ hai.
6. **Thiết kế mockup, duyệt, rồi mới dựng.** Dashboard được vẽ trên canvas trước, lãnh đạo duyệt bố cục xong mới dựng trong Power BI.
7. **Kể chuyện bằng kết luận, không bằng biểu đồ.** Tiêu đề mỗi trang là một câu kết luận. Biểu đồ chỉ là bằng chứng.

## 3. Kinh nghiệm domain áp dụng vào dự án

Những điểm sau tôi biết từ thực tế làm phân tích cho vay. Nếu bỏ qua, số trên dashboard sẽ sai một cách khó phát hiện:

- **Dư nợ là số dư (semi-additive):** cộng được theo chi nhánh, nhưng không cộng qua các tháng. Measure lấy đúng tháng chốt cuối cùng trong ngữ cảnh lọc.
- **Tỷ lệ duyệt tính trên hồ sơ đã có quyết định.** Khách tự hủy không vào mẫu số; tính sai chỗ này lệch khoảng 3 điểm %.
- **Vintage chỉ hợp lệ khi lứa đủ tuổi.** Ô của lứa chưa đủ tháng tuổi phải để trống, không hiện 0%. Lứa giải ngân trước khi có snapshot bị cắt dữ liệu từ bên trái (left-censoring), nên chỉ đưa vào từ lứa 2025Q1.
- **Roll rate trả lời câu hỏi mà vintage không trả lời được.** Vintage nhìn theo lứa giải ngân; roll rate nhìn theo thời điểm hiện tại: nợ đang trượt nhanh cỡ nào. Báo cáo rủi ro tốt cần cả hai.
- **Cầm đồ khác tín chấp ở tài sản đảm bảo.** Tổn thất thật là LGD (tổn thất khi vỡ nợ) sau khi bán tài sản, không phải dư nợ bị xóa.
- **A/B phải đo theo nhóm được phân công (intention-to-treat).** Khách nhóm đối chứng vẫn nhận SMS do lỗi vận hành (32 khách) được giữ nguyên trong nhóm; bản loại họ ra chỉ dùng để kiểm tra độ nhạy.

## 4. Cây vấn đề MECE

Câu hỏi gốc của CEO được tách thành 4 nhánh không chồng lấn. Mỗi nhánh tương ứng một trang dashboard.

```mermaid
graph LR
  Q["Tăng trưởng 68%:<br/>an toàn và có lãi không?"] --> A["Tăng nhờ đâu?<br/>(trang Tăng trưởng)"]
  Q --> B["Chất lượng có xấu đi?<br/>(trang Chất lượng)"]
  Q --> C["Mất bao nhiêu khi vỡ nợ?<br/>(trang Rủi ro)"]
  Q --> D["Thu tiền có hiệu quả?<br/>(trang Thu hồi, Chiến dịch)"]
  A --> A1["Số hồ sơ"]
  A --> A2["Tỷ lệ duyệt"]
  A --> A3["Khoản vay bình quân"]
  B --> B1["Vintage theo lứa"]
  B --> B2["PAR30 / NPL theo tháng"]
  C --> C1["Roll rate, cure rate"]
  C --> C2["Thu hồi tài sản, LGD"]
  D --> D1["Chi phí / đồng thu theo agency"]
  D --> D2["Uplift SMS và khoảng tin cậy"]
```

## 5. Metric tree: chỉ số đích và đòn bẩy

Chỉ số đích là **lợi nhuận sau rủi ro**: thu lãi phí trừ tổn thất tín dụng ròng. Mỗi nút con cộng hoặc nhân ra nút cha, nên lãnh đạo lần theo được đòn bẩy nào đang kéo con số. Cây này được dựng thành trang 7 của dashboard.

```mermaid
graph LR
  P["Lợi nhuận sau rủi ro<br/>17,1 tỷ (10T/2026)"] --> I["+ Thu lãi phí 20,2 tỷ"]
  P --> L["− Tổn thất ròng 3,1 tỷ"]
  I --> OS["Dư nợ bình quân 73,8 tỷ"]
  I --> Y["× Lợi suất 32,9%/năm"]
  OS --> D["+ Giải ngân 138,6 tỷ"]
  OS --> PR["− Thu gốc 108,0 tỷ"]
  D --> D1["Số hồ sơ 7.945"]
  D --> D2["× Tỷ lệ duyệt 77,4%"]
  D --> D3["× Khoản vay BQ 23,4 tr"]
  L --> W["Dư nợ bị xóa 9,1 tỷ"]
  L --> R["− Thu hồi 6,0 tỷ"]
  W --> W1["Roll 1-30 → 31-60"]
  W --> W2["DPD >90 → xóa nợ"]
  R --> R1["Thu hồi khi bán tài sản"]
  R --> R2["Tỷ lệ mất tài sản"]
```

![Cây chỉ số trong dashboard](images/page7.png)

| Chỉ số | Định nghĩa | Bẫy cần tránh |
|---|---|---|
| Dư nợ | Gốc còn lại của hợp đồng đang hoạt động tại tháng chốt cuối | Cộng qua các tháng ra số vô nghĩa |
| PAR30 / NPL | Dư nợ quá hạn >30 / >90 ngày trên tổng dư nợ | Dư nợ tăng nhanh pha loãng PAR30; phải xem kèm vintage |
| Tỷ lệ duyệt | Duyệt / hồ sơ đã có quyết định | Đưa khách tự hủy vào mẫu số |
| Vintage bad % | % hợp đồng của lứa từng quá hạn 30+ tính đến tháng tuổi n | Hiện 0% cho lứa chưa đủ tuổi |
| Roll rate | % dư nợ ở nhóm A cuối tháng trước chuyển sang nhóm B cuối tháng này | Gộp hợp đồng "rời dữ liệu" vào "tất toán" |
| LGD | 1 − (tiền bán tài sản ròng + khách tự trả) / dư nợ tại ngày xóa nợ | Bỏ qua các ca không thu hồi được tài sản |
| Chi phí / đồng thu | Phí agency / tiền thu trong khoảng thời gian agency tác nghiệp | Tính cả lượt gọi sau khi khách đã trả |

## 6. Dữ liệu và làm sạch (SQL Server)

Warehouse đi theo 3 lớp `raw → clean → dw`: lớp `dw` là star schema gồm 8 dimension và 9 fact. Build lại toàn bộ từ dữ liệu thô mất **63 giây**, có **26 kiểm thử tự động**: trượt một bài là pipeline dừng.

Một số lỗi bắt được và cách xử lý (đủ 25 quy tắc trong [docs/DECISIONS.md](docs/DECISIONS.md)):

| Lỗi | Phát hiện bằng | Xử lý | Nếu bỏ qua |
|---|---|---|---|
| Hệ thống cũ đếm DPD lớn hơn hệ thống mới đúng 1 ngày | So từng hợp đồng trên 3.793 cặp ở các tháng chồng lấn | Trừ 1 khi DPD > 0 | PAR30 có bước nhảy giả đúng tháng chuyển hệ thống |
| 1.292 giao dịch trùng do cổng thanh toán retry | `GROUP BY TXN_ID HAVING COUNT(*) > 1` | Bỏ trùng, đưa bản thừa vào kho cách ly | Tiền thu bị thổi phồng |
| Mã chi nhánh PGD047 không có trong bảng ánh xạ | `LEFT JOIN` rồi đếm dòng NULL | Gắn chi nhánh theo hợp đồng | `INNER JOIN` làm mất cả một chi nhánh mà không báo lỗi |
| Hợp đồng vay 10 triệu ghi giá trị tài sản 18 đồng | Lộ ra khi tính LTV (1 dòng LTV = 555.555) | LTV = NULL khi tài sản < 1 triệu | LTV trung bình toàn danh mục vô nghĩa |
| 899 hợp đồng đang trong hạn biến mất khỏi loan tape, không có ngày tất toán | Đối chiếu tháng sau với tháng trước | Tách thành trạng thái "Rời tape" | Tỷ lệ tất toán đẹp giả, che một lỗ hổng trích xuất |

Đối soát: dư nợ 31/10/2026 trong warehouse là **91.882.912.059 đ**, khớp từng đồng với loan tape. Roll rate tính từ fact mới khớp với cách tự nối bảng trực tiếp: **53,24%**.

## 7. Model và DAX (Power BI)

- Star schema, mọi quan hệ lọc một chiều từ dim sang fact. Không nối fact với fact. Ngày thanh lý tài sản là quan hệ inactive, measure bật bằng `USERELATIONSHIP` khi cần.
- **Role-playing dimension:** `dim_roll_state` nạp hai lần thành trạng thái đầu kỳ và cuối kỳ cho ma trận roll rate.
- 198 measure chia theo thư mục: danh mục, giải ngân, phễu, vintage, roll rate, thu hồi tài sản, lợi suất, cây chỉ số, thẻ KPI. Model lưu dạng **PBIP/TMDL** nên đọc và review được trên GitHub.

```dax
-- Dư nợ: semi-additive, lấy đúng tháng chốt cuối cùng trong ngữ cảnh
Dư nợ =
VAR _lastKey = MAX ( fact_loan_month[month_date_key] )
RETURN
    CALCULATE (
        SUM ( fact_loan_month[os] ),
        KEEPFILTERS ( fact_loan_month[status_group] = "ACTIVE" ),
        fact_loan_month[month_date_key] = _lastKey
    )

-- Roll rate: mỗi dòng của ma trận (trạng thái đầu kỳ) cộng đúng 100%
Roll rate % (theo dư nợ) =
DIVIDE (
    SUM ( fact_dpd_transition[os_from] ),
    CALCULATE ( SUM ( fact_dpd_transition[os_from] ), REMOVEFILTERS ( dim_roll_to ) )
)

-- LGD: tính trên các ca đã có kết quả (đã bán + mất tài sản), bỏ ca đang chờ bán
LGD % = VAR _r = [Tỷ lệ thu hồi %] RETURN IF ( NOT ISBLANK ( _r ), 1 - _r )
```

## 8. Thiết kế dashboard: storytelling, màu sắc, UI/UX

**Storytelling.**
- Mỗi trang trả lời đúng một nhánh của cây MECE.
- Tiêu đề trang là **một câu kết luận có số**, ví dụ "Lứa sau tốt hơn lứa trước: MOB12 giảm từ 18,6% xuống 13,6%", không phải tên biểu đồ.
- Thứ tự đọc giống thứ tự sếp hỏi: tăng nhờ đâu → có xấu đi không → mất bao nhiêu → thu tiền thế nào → nên làm gì.

**Màu sắc có ngữ nghĩa, dùng nhất quán trên 7 trang.**

| Màu | Ý nghĩa |
|---|---|
| Xanh dương `#2F5BEA` | Chỉ số chính, quy mô |
| Xanh ngọc `#14B8A6` | Tiền vào, tín hiệu tích cực |
| Cam `#F59E0B` | Cảnh báo (PAR30, roll rate) |
| Đỏ `#DC4C4C` | Nợ xấu, tổn thất |
| Xám `#94A3B8` | Thông tin phụ |

Dòng so sánh trên thẻ KPI đổi màu theo **hướng tốt/xấu của chỉ số**, không theo dấu tăng/giảm: PAR30 tăng thì đỏ, dư nợ tăng thì xanh.

**UI/UX.**
- Nền `#EEF1F5`, mỗi block là một thẻ trắng bo góc 12.
- Lưới cố định cho mọi trang: header 58px · hàng KPI 92px · hai hàng biểu đồ.
- Số hiển thị kiểu Việt Nam (91,9 tỷ; 8,45%).
- Ma trận vintage và roll rate dùng nền màu theo cường độ để mắt bắt ngay đường chéo nợ trượt.
- Nhãn số chỉ đặt trên series chính để biểu đồ không rối.
- Mockup được duyệt trên canvas trước khi dựng: mỗi phần tử trên mockup tương ứng đúng một visual có sẵn của Power BI.

| Trang | Câu kết luận |
|---|---|
| ![](images/page2.png) | **Tăng trưởng:** ít hồ sơ hơn nhưng duyệt nhiều hơn, 63,7% → 77,4% |
| ![](images/page3.png) | **Chất lượng:** lứa sau tốt hơn lứa trước; duyệt rộng hơn chưa làm lứa mới xấu đi |
| ![](images/page4.png) | **Rủi ro:** nợ xấu sinh ra ở bước 1-30 → 31-60; bán tài sản thu 86% nhưng 15% ca mất tài sản |
| ![](images/page5.png) | **Thu hồi:** từ 04/2026 giải ngân luôn vượt tiền thu; agency C đắt gấp 6,7 lần B |
| ![](images/page6.png) | **Chiến dịch:** uplift +3,1 điểm % nhưng khoảng tin cậy 95% vẫn chứa 0 |

## 9. Phát hiện chính

1. **Dư nợ 91,9 tỷ, tăng 68% so với cùng kỳ.** PAR30 về 8,45% từ đỉnh 22,9% (02/2025); NPL 3,24%.
2. **Tăng trưởng đến từ nới duyệt, không đến từ thêm khách.** Số hồ sơ đi ngang khoảng 800/tháng; tỷ lệ duyệt tăng 13,7 điểm %.
3. **Nới duyệt chưa làm xấu lứa mới.** Lứa 2026Q1 có 12,1% hợp đồng từng quá hạn 30+ ở tháng tuổi 6, ngang lứa trước. Cần theo dõi tới tháng tuổi 12.
4. **Nợ xấu hình thành sớm và gần như một chiều.** Khoảng 53–65% dư nợ DPD 1-30 rơi xuống 31-60 sau một tháng; từ 31-60 trở đi 79–86% trượt tiếp. Cure rate chỉ khoảng 10%.
5. **Tài sản đảm bảo bù được phần lớn nhưng không hết.** Bán tài sản thu 86% dư nợ, nhưng 15% ca xe máy không thu hồi được tài sản, nên LGD 26%.
6. **Agency rẻ nhất và đắt nhất chênh 6,7 lần**, dù tỷ lệ liên hệ được và hứa trả gần như nhau. Agency C tính phí theo lượt gọi.
7. **SMS chưa chứng minh được tác dụng.** Uplift +3,1 điểm %, khoảng tin cậy −0,1 → +6,3; nhóm đối chứng chỉ chiếm 21% mẫu.

## 10. Khuyến nghị

| # | Hành động | Người phụ trách | Đo bằng |
|---|---|---|---|
| 1 | Dồn lực đòi nợ vào 30 ngày đầu: nhắc trước hạn, gọi trong 7 ngày đầu quá hạn | Trưởng phòng Thu hồi | Roll 1-30 → 31-60 (hiện 52,8%) |
| 2 | Chuyển agency C sang tính phí theo % tiền thu, hoặc dồn hồ sơ sang B | Trưởng phòng Thu hồi | Chi phí / đồng thu |
| 3 | Chạy lại A/B SMS với nhóm đối chứng 50%, gộp nhiều đợt trước khi kết luận | Marketing | Khoảng tin cậy không chứa 0 |
| 4 | Xem lại định giá xe máy và quy trình giữ tài sản | Giám đốc Rủi ro | Tỷ lệ mất tài sản, LGD |

## 11. Giới hạn và điều tôi tự rà soát

- **Lợi nhuận ở đây là lợi suất sau rủi ro**, chưa trừ chi phí vốn, chi phí vận hành và dự phòng, vì dữ liệu chưa có ba khoản này.
- **Cầu nối dư nợ 2026 còn lệch 1,9 tỷ (khoảng 2%)** chưa giải thích được. Tôi để lộ phần lệch trên dashboard thay vì ép cho khớp.
- **Trong lúc dựng tôi đã sửa ba lỗi của chính mình:**
  - Vintage hiện 0% cho các lứa cũ, do lứa giải ngân trước khi có snapshot bị cắt dữ liệu.
  - Đo SMS sai phương pháp: lúc đầu loại khách bị nhiễm khỏi kết quả chính thay vì đo theo nhóm được phân công.
  - Hiểu sai cờ `is_after_paid` (lượt tác nghiệp sau khi khách đã trả, không tính phí).

## Cấu trúc thư mục

```
01-pawnco-lending-analytics/
├── dashboard/   PDF dashboard 7 trang
├── images/      ảnh từng trang
├── sql/         00_schemas → 50_analysis_showcase, run_all.sql, build_all_in_one.sql
├── docs/        DECISIONS.md (25 quy tắc làm sạch), DATA_MODEL.md
└── powerbi/     PawnCo Analysis.pbip + SemanticModel (TMDL) + Report (PBIR) + theme
```

**Chạy lại:** SQL Server 2022 → mở `sql/build_all_in_one.sql`, bấm F5. Kết quả đúng: 26 dòng `passed = 1`. Sau đó mở `powerbi/PawnCo Analysis.pbip` và Refresh.

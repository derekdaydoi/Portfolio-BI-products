# Game Analysis · Người chơi đông, nhưng doanh thu nằm trong tay vài người

**Phân tích một tháng vận hành game: người chơi, chuyển đổi sang trả tiền, giữ chân và cấu trúc doanh thu.**

> Tác giả: **Nguyễn Thái Hoàng** · Bối cảnh: bài test chuyên môn Business Intelligence Executive cho một công ty phát hành game
> Công cụ: Excel → Power BI (Power Query, DAX, custom visuals) · Dữ liệu mẫu mô phỏng lại Job Freelance cho một công ty game (không tiết lộ tên), tháng 06/2023.

![Overview](images/page1.png)

| Xem nhanh | |
|---|---|
| Dashboard (PDF, 5 trang) | [dashboard/Dashboard Game Analysis.pdf](dashboard/Dashboard%20Game%20Analysis.pdf) |
| File Power BI | [dashboard/Dashboard Game Analysis.pbix](dashboard/Dashboard%20Game%20Analysis.pbix) |
| Power Query (M) | [model/power-query/](model/power-query/) |
| Toàn bộ measure DAX | [model/dax-measures.md](model/dax-measures.md) |

---

## TL;DR

- **Câu hỏi:** game có 3.346 người chơi active trong tháng. Doanh thu 81M có bền không, và nên đổ nguồn lực vào kéo người mới hay giữ người cũ?
- **Câu trả lời:** chưa bền.
  - Chỉ **2,2% người chơi trả tiền**.
  - **8 người (10% payer) tạo ra 75% doanh thu.** Riêng một người đã chiếm khoảng 24%.
  - **Khoảng 89% doanh thu đến từ người chơi đã vào game hơn 30 ngày**, còn người mới tuần đầu gần như chưa trả tiền.
- **Đề xuất:** bảo vệ nhóm chi tiêu lớn bằng chương trình VIP. Song song, mở rộng số người trả tiền bằng gói nạp đầu giá thấp, và nâng tỷ lệ quay lại từ ngày 1 đến ngày 7.

---

## 1. Bối cảnh và đề bài

Đề bài cho một file Excel gồm hai sheet:

| Sheet | Dòng | Nội dung |
|---|---:|---|
| `logins-data-sample` | 15.840 | Lượt đăng nhập theo ngày: `user_id`, `created_date`, `first_login_date` |
| `game-transaction-data-sample` | 802 | Giao dịch nạp tiền: mã giao dịch, kênh thanh toán, số tiền, người chơi, ngày đăng nhập đầu tiên |

Người đọc dashboard là **Head of Product / LiveOps**. Pain point của họ:

| Pain point | Câu hỏi cụ thể |
|---|---|
| Không biết doanh thu đến từ đâu | Doanh thu tập trung hay phân tán? Người mới hay người cũ? |
| Đốt tiền kéo người mới mà không biết có giữ được không | Bao nhiêu người quay lại sau 1, 3, 7, 14 ngày? |
| Không biết nút thắt nằm ở traffic hay ở chuyển đổi | Người chơi tăng thì người trả tiền có tăng theo không? |
| Không biết kênh thanh toán nào quan trọng | Mất một kênh thì mất bao nhiêu doanh thu? |

## 2. Cách tôi xử lý đề bài

1. **Đọc đề như đọc yêu cầu của sếp.** "Phân tích tình hình kinh doanh" được chuyển thành ba câu hỏi có thể ra quyết định: quy mô người chơi, khả năng kiếm tiền, độ bền của doanh thu.
2. **Kiểm tra dữ liệu trước khi tin.** Khoảng thời gian, trùng lặp, giá trị rỗng, giao dịch số tiền ≤ 0, giao dịch xảy ra trước ngày đăng nhập đầu tiên.
3. **Chọn đơn vị phân tích phù hợp.** Một tháng dữ liệu thì nhìn theo tuần, và theo tuổi người chơi tính từ ngày đầu tiên vào game (D0, D1-7, D8-30, D31+).
4. **Dựng chỉ số theo phễu:** active → mới / quay lại → trả tiền → doanh thu.
5. **Viết nhận định có số đi kèm** và kết bằng hành động, không dừng ở mô tả biểu đồ.

## 3. Kinh nghiệm domain áp dụng

- **Payer CVR thấp là bình thường với game miễn phí** (thường 1–5%). Điều cần nhìn là doanh thu có bị dồn vào vài "cá voi" (người chi tiêu rất lớn) hay không. Bình quân (ARPPU) che mất điều này; phải xem phân phối.
- **Retention D1/D7/D14 là chỉ báo sớm của doanh thu tương lai.** Người không ở lại sau tuần đầu gần như không bao giờ trả tiền.
- **Tách doanh thu theo tuổi người chơi** để biết game đang sống nhờ người mới hay người cũ. Hai trường hợp dẫn tới hai chiến lược hoàn toàn khác nhau.
- **Kênh thanh toán là rủi ro vận hành.** Một kênh chiếm gần nửa doanh thu mà gặp sự cố thì doanh thu rơi ngay.

## 4. Cây vấn đề MECE

```mermaid
graph LR
  Q["Doanh thu 81M<br/>có bền không?"] --> A["Quy mô người chơi"]
  Q --> B["Chuyển đổi sang trả tiền"]
  Q --> C["Cấu trúc doanh thu"]
  A --> A1["Người mới / quay lại"]
  A --> A2["Retention D1 · D3 · D7 · D14"]
  B --> B1["Payer CVR theo tuần"]
  B --> B2["Phễu active → payer"]
  C --> C1["Theo tuổi người chơi<br/>D0-7 · D8-30 · D31+"]
  C --> C2["Độ tập trung payer"]
  C --> C3["Theo kênh thanh toán"]
```

## 5. Metric tree

```mermaid
graph LR
  R["Doanh thu<br/>81,06M"] --> U["Người chơi active<br/>3.346"]
  R --> CVR["× Payer CVR<br/>2,2%"]
  R --> AR["× Doanh thu / payer (ARPPU)<br/>1,08M"]
  U --> N["Người mới 2.092"]
  U --> RT["Người quay lại"]
  N --> D1["Retention D1 30,8%"]
  N --> D7["Retention D7 12,6%"]
  AR --> TX["Giao dịch / payer"]
  AR --> AV["Giá trị / giao dịch"]
```

| Chỉ số | Định nghĩa trong model | Ghi chú |
|---|---|---|
| All Active User | Số người chơi có đăng nhập (đếm khác nhau) | |
| New Users | Người chơi có ngày đăng nhập trùng ngày đầu tiên | |
| Unique Payers | Người chơi có giao dịch hợp lệ | Hợp lệ = đủ mã, số tiền > 0, có ngày |
| Payer CVR | Unique Payers / All Active User | |
| ARPPU (`Avg Payer`) | Doanh thu / Unique Payers | Bình quân bị kéo lệch mạnh bởi cá voi |
| Retention Dn | Người mới quay lại đúng ngày thứ n / New Users | |
| Revenue D0-7 / D8-30 | Doanh thu theo số ngày từ lần đăng nhập đầu đến lúc giao dịch | |

## 6. Dữ liệu và làm sạch (Power Query)

**Bảng đăng nhập** ([fact_login.m](model/power-query/fact_login.m)):
- Bỏ cột rác và dòng trống.
- **Xóa trùng theo (ngày, người chơi)**, vì một người đăng nhập nhiều lần trong ngày chỉ tính một lượt.
- Thêm `duration_day` (số ngày từ lần đầu vào game), cờ người mới / quay lại, và `cohort_month`.

**Bảng giao dịch** ([fact_transaction.m](model/power-query/fact_transaction.m)):
- Trim chữ, chuẩn hóa kênh thanh toán về chữ thường.
- **Cờ `is_valid_transaction`**: loại giao dịch thiếu mã, thiếu người chơi, số tiền ≤ 0 hoặc thiếu ngày.
- **Nhóm tuổi người chơi lúc trả tiền**: D0 / D1-D7 / D8-D30 / D31-D90 / D90+. Giao dịch có ngày đứng trước ngày đăng nhập đầu tiên được gắn nhãn "Invalid"; kết quả là không có giao dịch nào như vậy.
- Cờ trả tiền ngay trong ngày đầu, cột năm/tháng để sắp xếp.

**Bảng ngày** viết bằng DAX: có cột `Week-Month` (W1–W5 của mỗi tháng) để xem theo tuần.

## 7. Model và DAX

Hai bảng fact nối với một bảng ngày chung. Measure chia thành ba nhóm: KPI lõi, so sánh với tuần/tháng trước, và retention ([xem đủ](model/dax-measures.md)).

```dax
Unique Payers =
CALCULATE ( DISTINCTCOUNT ( Fact_Transaction[user_id] ), Fact_Transaction[is_valid_transaction] = 1 )

Payer CVR = DIVIDE ( [Unique Payers], [All Active User] )

D7 Retention Rate = DIVIDE ( [D7 Retained Users], [New Users] )

-- Dòng so sánh trên thẻ KPI: mũi tên lên/xuống kèm % so với tuần trước
% Rev Display =
VAR WoWChange = [% Rev WoW]
VAR PercentageText = FORMAT ( ABS ( WoWChange ), "0.0%" )
RETURN IF ( WoWChange > 0, UNICHAR ( 9650 ) & " " & PercentageText & " with PW",
       IF ( WoWChange < 0, UNICHAR ( 9660 ) & " " & PercentageText & " with PW", "- with PW" ) )
```

## 8. Thiết kế dashboard: storytelling, màu sắc, UI/UX

**Storytelling theo phễu, mỗi trang một câu hỏi:**

| Trang | Câu hỏi |
|---|---|
| Overview | Bức tranh chung: bao nhiêu người chơi, bao nhiêu người trả tiền, bao nhiêu doanh thu? |
| User Scale | Người chơi đến từ đâu: mới hay quay lại? Giữ chân được bao nhiêu? (heatmap cohort D1–D14) |
| Monetization | Người chơi chuyển thành người trả tiền thế nào? Doanh thu đến từ tuổi người chơi nào? |
| Revenue & Risk | Doanh thu theo ngày, theo kênh thanh toán, theo nhóm người chơi: rủi ro tập trung ở đâu? |
| Analysis | Kết luận và hành động, viết thành văn |

**Màu sắc theo nguyên tắc "xám hết, chỉ tô màu cái cần nhìn":**
- Nền và cột người chơi để xám.
- Chỉ dùng **xanh lá cho doanh thu và người trả tiền**, **xanh dương cho người chơi active**.
- Mắt người đọc đi thẳng vào hai đại lượng tiền và người.

**UI/UX:**
- Thanh chuyển trang dạng nút ở đầu trang.
- Thẻ KPI có dòng so sánh với tuần trước, mũi tên ▲▼ đổi màu xanh/đỏ bằng measure màu.
- Phễu active → payer đặt ngay trang đầu để lộ điểm nghẽn.
- Bộ lọc tuần và tháng đặt cố định ở cùng một vị trí trên mọi trang.

![User Scale](images/page2.png)
![Monetization](images/page3.png)
![Revenue & Risk](images/page4.png)

## 9. Phát hiện chính (đã kiểm lại trên dữ liệu)

1. **Có người chơi, nhưng rất ít người trả tiền.** 3.346 người chơi active, 2.092 người mới, chỉ 75 người trả tiền: **CVR 2,2%**. CVR theo tuần dao động 1,9–2,6%, tức là người chơi tăng nhưng người trả tiền không tăng theo.
2. **Doanh thu cực kỳ tập trung.**
   - **10% payer (8 người) tạo ra 75% doanh thu; 20% payer tạo ra 89%.**
   - Người chi nhiều nhất nạp 19,3M, khoảng 24% doanh thu của cả tháng.
   - Payer trung vị chỉ chi 100K, trong khi ARPPU là 1,08M. Con số bình quân đang che sự thật.
3. **Game sống nhờ người chơi lâu năm.** Người chơi vào game dưới 7 ngày chỉ đóng góp **2,5% doanh thu**, nhóm 8–30 ngày khoảng 9%. **Khoảng 89% doanh thu đến từ người đã vào game hơn 30 ngày.**
4. **Giữ chân người mới yếu.** Retention D1 30,8%, D7 12,6%, D14 8,3%. Tuần 2 có nhiều người mới nhất (730) nhưng D7 chỉ 5%: kéo người về rồi để rơi.
5. **Kênh thanh toán:**
   - **Ví điện tử chiếm 47% doanh thu** (424 giao dịch, 32 người).
   - **Chuyển khoản ngân hàng chỉ có 7 người nhưng chiếm 27% doanh thu.** Đây là kênh của nhóm cá voi.

## 10. Khuyến nghị

| # | Hành động | Đo bằng |
|---|---|---|
| 1 | **Chương trình VIP cho khoảng 20 người chi tiêu lớn nhất:** chăm sóc riêng, ưu đãi theo mốc nạp. Mất một người là mất khoảng 5–24% doanh thu. | Doanh thu nhóm top 20%, tỷ lệ giữ chân VIP |
| 2 | **Gói nạp đầu giá thấp** trong 7 ngày đầu để chuyển người mới thành người trả tiền lần đầu | CVR người mới, doanh thu D0-7 |
| 3 | **Cải thiện vòng lặp ngày 1–7:** quà đăng nhập, nhiệm vụ tuần đầu, đặc biệt cho đợt người mới lớn như tuần 2 | Retention D1, D7 |
| 4 | **Đảm bảo ổn định ví điện tử và chuyển khoản**, có kênh dự phòng | Tỷ lệ giao dịch lỗi theo kênh |

## 11. Tự rà soát sau khi xem lại

Khi dựng lại câu chuyện cho portfolio, tôi kiểm lại từng nhận định trên dữ liệu và sửa ba chỗ trong bản phân tích ban đầu:

- **"Người chơi active giảm còn 0,5K ở tuần 5" là ảo giác dữ liệu.** Tuần 5 chỉ có 2 ngày (29–30/6), các tuần khác có 7 ngày. Muốn so tuần với tuần, phải dùng số bình quân mỗi ngày, hoặc gộp hai ngày đó vào tuần 4.
- **Bản cũ viết "nhóm D8-30 tạo doanh thu cao hơn nhóm mới"**: câu này đúng, nhưng bỏ sót ý chính là gần 90% doanh thu đến từ người chơi trên 30 ngày.
- **Bảng giao dịch chưa xóa trùng.** Có 2 mã giao dịch xuất hiện hai lần với cùng số tiền, nên doanh thu bị cộng thừa 166.667 đ (0,2%). Số giao dịch thì đúng vì đếm mã khác nhau. Cách sửa: thêm bước xóa trùng theo `transaction_id` trong Power Query, giống bảng đăng nhập.

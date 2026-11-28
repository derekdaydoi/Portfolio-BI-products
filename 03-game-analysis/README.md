# Game Analysis · Người chơi đông, nhưng doanh thu nằm trong tay vài người

> Tác giả: **Nguyễn Thái Hoàng** · Excel → Power BI (Power Query, DAX) · Dữ liệu mẫu mô phỏng lại Job Freelance cho một công ty game (không tiết lộ tên), tháng 06/2023.

![Overview](images/page1.png)

| Xem nhanh | |
|---|---|
| Dashboard (PDF, 5 trang) | [dashboard/Dashboard Game Analysis.pdf](dashboard/Dashboard%20Game%20Analysis.pdf) |
| File Power BI | [dashboard/Dashboard Game Analysis.pbix](dashboard/Dashboard%20Game%20Analysis.pbix) |
| Power Query và DAX | [model/](model/) |

## TL;DR

- **Câu hỏi:** doanh thu 81M từ 3.346 người chơi có bền không? Nên kéo người mới hay giữ người cũ?
- **Trả lời: chưa bền.**
  - Chỉ **2,2%** người chơi trả tiền.
  - **8 người (10% payer) tạo 75% doanh thu**; một người chiếm khoảng 24%.
  - **Khoảng 89% doanh thu đến từ người chơi đã vào game hơn 30 ngày.**
- **Đề xuất:** giữ nhóm chi tiêu lớn bằng VIP, gói nạp đầu giá thấp cho người mới, cải thiện giữ chân ngày 1–7.

## Đề bài và cách tiếp cận

Người đọc là **Head of Product / LiveOps**, với 4 câu hỏi: doanh thu đến từ ai, người mới có ở lại không, nút thắt ở traffic hay chuyển đổi, kênh thanh toán nào quan trọng.

Một tháng dữ liệu nên tôi nhìn theo tuần và theo tuổi người chơi (D0-7, D8-30, D31+), dựng phễu active → payer → doanh thu.

```mermaid
graph LR
  R["Doanh thu<br/>81,06M"] --> U["Người chơi active<br/>3.346"]
  R --> CVR["× Payer CVR<br/>2,2%"]
  R --> AR["× ARPPU<br/>1,08M"]
  U --> N["Người mới 2.092"]
  N --> D1["Retention D1 30,8%"]
  N --> D7["Retention D7 12,6%"]
```

## Dữ liệu và model

- 2 sheet: đăng nhập (15.840 dòng), giao dịch (802 dòng).
- Power Query: xóa trùng đăng nhập theo (ngày, người chơi); cờ giao dịch hợp lệ (đủ mã, số tiền > 0, có ngày); nhóm tuổi người chơi lúc trả tiền.
- Hai fact nối một bảng ngày chung; measure chia 3 nhóm: KPI lõi, so tuần trước, retention.

## Dashboard

5 trang: Overview → User Scale → Monetization → Revenue & Risk → Analysis. Màu theo nguyên tắc **xám hết, chỉ tô cái cần nhìn**: xanh lá cho doanh thu và payer, xanh dương cho người chơi active.

![User Scale](images/page2.png)
![Monetization](images/page3.png)
![Revenue & Risk](images/page4.png)

## Phát hiện

1. **CVR 2,2%** (75 payer), dao động 1,9–2,6% theo tuần: người chơi tăng nhưng payer không tăng theo.
2. **Doanh thu cực kỳ tập trung:** 20% payer tạo 89% doanh thu. Payer trung vị chi 100K trong khi ARPPU 1,08M, nên số bình quân đang che sự thật.
3. **Người chơi dưới 7 ngày chỉ đóng góp 2,5% doanh thu.**
4. **Giữ chân yếu:** D1 30,8%, D7 12,6%, D14 8,3%. Tuần 2 có nhiều người mới nhất (730) nhưng D7 chỉ 5%.
5. **Ví điện tử 47% doanh thu; chuyển khoản chỉ 7 người nhưng 27%**: đây là kênh của nhóm cá voi.

## Khuyến nghị

1. **VIP cho khoảng 20 người chi nhiều nhất**: mất một người là mất 5–24% doanh thu.
2. **Gói nạp đầu giá thấp** trong 7 ngày đầu.
3. **Quà đăng nhập, nhiệm vụ tuần đầu** để nâng D1, D7.
4. **Kênh thanh toán dự phòng** cho ví điện tử và chuyển khoản.

## Tự rà soát

- "Người chơi giảm ở tuần 5" là ảo giác: tuần 5 chỉ có 2 ngày. Phải so bằng bình quân mỗi ngày.
- Bản gốc bỏ sót ý chính: gần 90% doanh thu đến từ người chơi trên 30 ngày.
- 2 mã giao dịch bị trùng làm doanh thu thừa 166.667 đ (0,2%); cần xóa trùng theo `transaction_id`.

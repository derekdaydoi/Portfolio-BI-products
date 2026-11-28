# Outbound Telesales · Lead rơi ở khâu nào trong phễu gọi điện?

> Tác giả: **Nguyễn Thái Hoàng** · Excel → Power BI dataset (Power BI Service) → report live connection · Dữ liệu đã thay bằng số giả.

![Overview](images/page1.png)

| Xem nhanh | |
|---|---|
| Dashboard (PDF, 6 trang) | [dashboard/OB_Sale Dashboard_2026.pdf](dashboard/OB_Sale%20Dashboard_2026.pdf) |
| Ảnh từng trang | [images/](images/) |

> Không có file `.pbix`: report kết nối trực tiếp tới dataset nội bộ trên Power BI Service.

## TL;DR

- **Câu hỏi của trưởng phòng telesales:** gọi nhiều hơn nhưng khách kích hoạt thẻ không tăng. Lead rơi ở đâu, agent nào cần kèm?
- **Trả lời:**
  - Khách nhấc máy không phải vấn đề (65,9%).
  - **Chỉ 23% khách nhấc máy đi tới trao đổi tích cực**: đây là chỗ mất nhiều nhất.
  - Tỷ lệ kích hoạt giữa các agent chênh 4 lần (0,87% – 3,68%).

## Đề bài và cách tiếp cận

| Người dùng | Pain point |
|---|---|
| Trưởng phòng | Báo cáo Excel làm tay, mỗi team tính một kiểu |
| Team lead | Không biết agent nào cần kèm |
| Quản lý chiến dịch | Không biết nguồn lead nào đáng tiền |

Việc đầu tiên là **chốt định nghĩa**: trang Rules ghi rõ cửa sổ ghi nhận (mở thẻ 0–90 ngày, kích hoạt/chi tiêu/thấu chi 0–60 ngày sau cuộc gọi), để agent không được tính công cho khách tự kích hoạt. Sau đó mọi chỉ số được gắn vào đúng một bước của phễu.

**Metric tree (nhánh Telesales, 11/2025 – 10/03/2026):** mỗi bước dùng bước liền trước làm mẫu số.

```mermaid
graph LR
  L["Lead khai thác<br/>77.586"] --> P["Nhấc máy 51.151<br/>65,9% lead"]
  P --> CA["Trao đổi tích cực 11.729<br/>22,9% người nhấc máy"]
  CA --> ACT["Kích hoạt 1.308<br/>11,2% trao đổi tích cực"]
```

| Chỉ số trên dashboard | Mẫu số |
|---|---|
| % Pickup, % Call Active, % Actived KT | Lead khai thác |
| % Actived PG | Lead phân giao |
| Actived in CA | Khách trao đổi tích cực |

## Dashboard

6 trang: Overview → Lead Sources → Telesales → Service → Sale Tool (từng agent) → Rules. Navy cho khung, cam cho dữ liệu; **xanh/đỏ chỉ dùng cho chiều thay đổi so với tháng trước**. Ngưỡng ghi thẳng vào tiêu đề, ví dụ "% Pickup (min 50%)".

| | |
|---|---|
| ![](images/page2.png) | ![](images/page3.png) |
| ![](images/page4.png) | ![](images/page5.png) |

## Phát hiện

1. **Nút thắt là chất lượng hội thoại:** 77% người nhấc máy không đi tới trao đổi tích cực.
2. **Nhấc máy không phân biệt được agent giỏi và yếu** (mọi agent đều 50–66%); trao đổi tích cực và chốt mới tạo ra khoảng cách 4 lần.
3. **Nguồn lead co lại:** lead phân giao giảm từ 58K (12/2025) xuống 28K (02/2026); gần như không bỏ sót lead (gap 1,8–3,1%).
4. **Nhánh Service xuống dưới ngưỡng:** nhấc máy từ 54% còn 36%, thấp hơn mức tối thiểu 50%. Đây là dấu hiệu danh sách số điện thoại kém.

## Khuyến nghị

1. Chuẩn hóa **kịch bản 30 giây đầu** theo agent giỏi nhất.
2. Chấm KPI agent bằng **% kích hoạt trên lead khai thác**, không bằng số cuộc gọi.
3. Làm sạch danh sách lead nhánh Service trước khi phân giao tiếp.
4. Bổ sung nguồn lead mới.

## Tự rà soát

- Một số trục tháng sắp theo giá trị, không theo thời gian; cần sắp theo cột năm-tháng dạng số.
- Tháng 03/2026 chỉ có dữ liệu tới ngày 10, nên cột tháng 3 thấp không phải là sụt giảm.
- Biểu đồ Overview có 7 series trên 2 trục, quá dày; nên tách phễu và xu hướng.

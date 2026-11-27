# Outbound Telesales · Lead rơi ở khâu nào trong phễu gọi điện?

**Dashboard quản trị telesales outbound cho mảng thẻ tín dụng của một ngân hàng: từ lead được phân giao đến khách kích hoạt sản phẩm.**

> Tác giả: **Nguyễn Thái Hoàng**
> Công cụ: Excel → Power BI dataset (publish lên Power BI Service) → report live connection · DAX, conditional formatting, custom visuals. Dữ liệu đã được thay bằng số giả.

![Overview](images/page1.png)

| Xem nhanh | |
|---|---|
| Dashboard (PDF, 6 trang) | [dashboard/OB_Sale Dashboard_2026.pdf](dashboard/OB_Sale%20Dashboard_2026.pdf) |
| Ảnh từng trang | [images/](images/) |

> File `.pbix` không đưa lên: report kết nối trực tiếp tới dataset nội bộ trên Power BI Service nên không mở được ngoài môi trường đó. Toàn bộ logic chỉ số được mô tả ở mục 5–7.

---

## TL;DR

- **Câu hỏi của trưởng phòng telesales:** gọi nhiều hơn mỗi tháng nhưng số khách kích hoạt thẻ không tăng tương ứng. Lead rơi ở đâu, agent nào cần kèm?
- **Câu trả lời:**
  - Nút thắt không nằm ở việc khách nhấc máy (65,9%).
  - **Nút thắt nằm ở bước biến cuộc gọi thành cuộc trao đổi thật: chỉ 23% khách nhấc máy đi tới trao đổi tích cực.**
  - Agent cùng nguồn lead nhưng tỷ lệ kích hoạt chênh nhau 4 lần (0,87% – 3,68%).
- **Đề xuất:** đào tạo kịch bản 30 giây đầu theo cách của agent giỏi nhất; chấm KPI agent bằng tỷ lệ kích hoạt trên lead khai thác thay vì số cuộc gọi; sửa nhánh Service có tỷ lệ nhấc máy rơi dưới ngưỡng 50%.

---

## 1. Bối cảnh và đề bài

Trung tâm telesales outbound gọi cho khách hàng để bán mới và thúc đẩy dùng các sản phẩm thẻ:
- phát hành thẻ (PHT);
- kích hoạt thẻ;
- phát sinh chi tiêu (PSCT);
- thấu chi (OD).

Lead được chia thành 3 nhóm chiến dịch: **Service**, **Telesales – Bán mới** và **Telesales – Thúc đẩy**. Dữ liệu là file Excel log cuộc gọi và kết quả, được làm sạch và mô hình hóa thành dataset Power BI dùng chung cho cả phòng.

| Người dùng | Pain point | Câu hỏi |
|---|---|---|
| Trưởng phòng telesales | Báo cáo Excel mỗi tháng làm tay, mỗi người tính một kiểu | Một bộ số chuẩn: lead, cuộc gọi, nhấc máy, kích hoạt so với tháng trước |
| Team lead | Không biết agent nào cần kèm | Agent nào nhấc máy tốt nhưng không chốt được? |
| Quản lý chiến dịch | Không biết nguồn lead nào đáng tiền | Chiến dịch nào có tỷ lệ kích hoạt cao, chiến dịch nào đang xuống? |

## 2. Cách tôi xử lý đề bài

1. **Chuẩn hóa định nghĩa trước tiên.** Trước khi có dashboard, mỗi team tính tỷ lệ kích hoạt một kiểu. Tôi viết trang **Rules** ghi rõ cách ghi nhận từng loại kích hoạt và từng chỉ số, để cả phòng nói cùng một ngôn ngữ.
2. **Dựng phễu chuẩn của telesales** rồi gắn mọi chỉ số vào đúng một bước của phễu.
3. **So mọi chỉ số với tháng trước**, dùng điểm % (pts) cho tỷ lệ, để quản lý thấy ngay chiều đi.
4. **Đi từ tổng thể → nguồn lead → kênh → từng agent**, vì người dùng cuối cùng phải ra được hành động cho một người cụ thể.

## 3. Kinh nghiệm domain áp dụng

- **Cửa sổ ghi nhận (attribution window):** một khách chỉ được tính "Actived" nếu sự kiện xảy ra trong một khoảng ngày sau cuộc gọi.
  - Mở thẻ: 0–90 ngày sau cuộc gọi.
  - Kích hoạt, chi tiêu, thấu chi: 0–60 ngày.

  Không có cửa sổ này thì agent được tính công cho cả những khách tự kích hoạt.
- **Lead phân giao khác lead khai thác.** Phần chênh lệch (gap) là lead bị bỏ sót, phải theo dõi riêng.
- **Tỷ lệ nhấc máy có ngưỡng vận hành tối thiểu 50%.** Dưới ngưỡng này thường là do chất lượng danh sách số điện thoại, không phải do agent.
- **Đánh giá agent theo tỷ lệ chuyển đổi, không theo số cuộc gọi.** Gọi nhiều mà không chốt chỉ làm tốn lead.

## 4. Cây vấn đề MECE

```mermaid
graph LR
  Q["Vì sao gọi nhiều hơn<br/>mà kích hoạt không tăng?"] --> A["Đầu vào lead"]
  Q --> B["Tiếp cận được khách"]
  Q --> C["Chất lượng hội thoại"]
  Q --> D["Khác biệt giữa người và kênh"]
  A --> A1["Số lead phân giao theo tháng"]
  A --> A2["Gap phân giao vs khai thác"]
  B --> B1["% nhấc máy (ngưỡng 50%)"]
  C --> C1["% trao đổi tích cực"]
  C --> C2["% kích hoạt / trao đổi tích cực"]
  D --> D1["Service vs Bán mới vs Thúc đẩy"]
  D --> D2["Từng agent"]
```

## 5. Metric tree: phễu outbound

```mermaid
graph LR
  ACT["Khách kích hoạt<br/>1.308"] --> L["Lead khai thác<br/>77.586"]
  ACT --> P["× % nhấc máy<br/>65,9%"]
  ACT --> CA["× % trao đổi tích cực / nhấc máy<br/>22,9%"]
  ACT --> CV["× % kích hoạt / trao đổi tích cực<br/>11,2%"]
  L --> LA["Lead phân giao 78,2K"]
  L --> GAP["− Gap lead chưa khai thác"]
  CV --> T1["Phát hành thẻ"]
  CV --> T2["Kích hoạt thẻ"]
  CV --> T3["Phát sinh chi tiêu"]
  CV --> T4["Thấu chi"]
```

*(Số của nhánh Telesales, giai đoạn 11/2025 – 10/03/2026.)*

| Chỉ số | Định nghĩa |
|---|---|
| Allocated Leads | Lead được phân giao |
| Total Leads | Lead thực sự được khai thác (gọi ít nhất một lần) |
| % Pickup | Khách nhấc máy và trao đổi / lead khai thác |
| % Call Active | Khách trao đổi tích cực / lead khai thác |
| % Actived KT | Khách kích hoạt / lead khai thác |
| % Actived PG | Khách kích hoạt / lead phân giao |
| Actived in CA | Khách kích hoạt / khách trao đổi tích cực |
| PM Value, pts | Giá trị tháng trước; chênh lệch tỷ lệ tính bằng điểm % |

## 6. Dữ liệu và làm sạch

- Nguồn: Excel log cuộc gọi, danh sách lead phân giao, kết quả mở / kích hoạt thẻ.
- Làm sạch trong Power Query:
  - chuẩn hóa mã agent và tên chiến dịch;
  - gom chiến dịch về 3 nhóm (Service, Bán mới, Thúc đẩy);
  - ghép kết quả sản phẩm với cuộc gọi theo khách hàng và **chỉ giữ sự kiện nằm trong cửa sổ ghi nhận**.
- Model gồm: bảng `Calendar`, dim chiến dịch (`Cat`), dim agent (`Dim_Agent`), bảng measure `DAX` và một bảng measure hiển thị (`Display`) chuyên trả về chữ cho thẻ KPI.
- Dataset được publish lên Power BI Service. Report dùng live connection để cả phòng dùng chung một nguồn số.

## 7. DAX: các nhóm measure

- **Phễu:** `All_Data_phân giao`, `Total Cus`, `Total Call`, `Total Pickup`, `Total Call_Active`, `Total Actived`.
- **Tỷ lệ:** `%Pickup`, `%Call_Active`, `%Actived KT`, `%Actived/Leads Allocation`, `%Actived/Call_Active`, `% Gap leads`.
- **So sánh tháng trước:** `Total Data PM`, `Total Cus PM`, `Total Call PM`, `% Pickup MoM`, `%Call_Active PM`, `%Actived PM`.
- **Hiển thị:** `%Pickup Display`, `MoM Display`, … trả về chuỗi có mũi tên ▲▼ và đơn vị "pts", màu xanh/đỏ theo chiều tốt/xấu.
- **Theo sản phẩm:** `PHT`, `OD`, `Kich_hoat`, `PSCT` cho biểu đồ chi tiết kích hoạt từng agent.

## 8. Thiết kế dashboard: storytelling, màu sắc, UI/UX

**Storytelling theo đúng hành trình của quản lý.**

| Trang | Câu hỏi |
|---|---|
| Overview | Tháng này tốt hay xấu hơn tháng trước, ở chỉ số nào? |
| Lead Sources | Lead đến từ đâu, có bị bỏ sót không (gap)? |
| Telesales Performance | Phễu telesales rơi ở bước nào? |
| Service Performance | Nhánh Service có giữ được ngưỡng nhấc máy? |
| Sale Tool | Agent nào cần kèm, kèm ở bước nào? |
| Rules | Định nghĩa chỉ số và cửa sổ ghi nhận |

**Màu sắc:**
- Màu thương hiệu ngân hàng: **xanh navy cho khung, cam cho dữ liệu**.
- Phễu dùng dải cam đậm → nhạt theo từng bước.
- **Xanh lá / đỏ chỉ dùng cho chiều thay đổi so với tháng trước.**
- Bảng agent tô nền xanh theo cường độ ở cột tỷ lệ kích hoạt, để người giỏi nhất nổi lên ngay.

**UI/UX:**
- Menu dọc bên trái, có nút quay lại.
- Hàng 6 thẻ KPI giống nhau trên mọi trang, mỗi thẻ có giá trị tháng trước và chênh lệch.
- **Ngưỡng mục tiêu ghi thẳng vào tiêu đề** ("% Pickup (min 50%)"); bảng agent có dấu ✔ cho người đạt ngưỡng.
- Bộ lọc tháng, nhóm chiến dịch, agent và khoảng ngày đặt cùng một chỗ.

| | |
|---|---|
| ![](images/page2.png) | ![](images/page3.png) |
| ![](images/page4.png) | ![](images/page5.png) |

## 9. Phát hiện chính

1. **Nút thắt nằm ở chất lượng hội thoại, không phải ở việc gọi được cho khách.**
   - Phễu telesales: 77.586 lead → 51.151 nhấc máy (65,9%) → 11.729 trao đổi tích cực → 1.308 kích hoạt.
   - **77% người nhấc máy không đi tới trao đổi tích cực.** Đây là chỗ mất nhiều nhất.
2. **Chênh lệch giữa các agent rất lớn dù cùng nguồn lead.**
   - Tỷ lệ kích hoạt trên lead khai thác dao động **0,87% – 3,68%**.
   - Agent giỏi nhất (3,68%) có tỷ lệ trao đổi tích cực 20,1%.
   - Tỷ lệ nhấc máy của mọi agent đều quanh 50–66%, nên **nhấc máy không phân biệt được agent giỏi và agent yếu**; trao đổi tích cực và chốt mới là thứ phân biệt.
3. **Nguồn lead co lại.** Lead phân giao giảm từ 58K (12/2025) xuống 28K (02/2026). Gap giữa phân giao và khai thác chỉ 1,8–3,1%, tức là gần như không bỏ sót lead.
4. **Nhánh Service đang xuống.** Tỷ lệ nhấc máy giảm từ 54% (12/2025) xuống 36% (03/2026), **thấp hơn ngưỡng tối thiểu 50%**. Đây là dấu hiệu chất lượng danh sách số điện thoại.

## 10. Khuyến nghị

| # | Hành động | Đo bằng |
|---|---|---|
| 1 | Ghi âm và chuẩn hóa **kịch bản 30 giây đầu** theo agent giỏi nhất; đào tạo lại nhóm có tỷ lệ trao đổi tích cực dưới 10% | % trao đổi tích cực / nhấc máy |
| 2 | Chấm KPI agent bằng **% kích hoạt trên lead khai thác**, không bằng số cuộc gọi | Độ phân tán tỷ lệ kích hoạt giữa các agent |
| 3 | Làm sạch lại danh sách lead của nhánh Service trước khi phân giao tiếp | % nhấc máy ≥ 50% |
| 4 | Bổ sung nguồn lead mới khi lead phân giao còn chưa bằng nửa tháng 12 | Lead phân giao / tháng |

## 11. Tự rà soát sau khi xem lại

- **Một số trục tháng sắp xếp theo giá trị, không theo thời gian** (2025-12 đứng trước 2025-11, các tháng 2026 đứng trước 2025). Người đọc dễ hiểu sai xu hướng. Cách sửa: sắp xếp theo cột năm-tháng dạng số.
- **Tháng 03/2026 chỉ có dữ liệu tới ngày 10.** Cột tháng 3 thấp là do thiếu ngày, không phải do sụt giảm. Cần ghi chú "tháng chưa đủ", hoặc so bằng số bình quân mỗi ngày.
- **Thẻ KPI so với tháng trước khi bộ lọc tháng để "All"** chưa rõ nghĩa. Nên mặc định chọn tháng gần nhất.
- **Biểu đồ Overview Performance có 7 series trên 2 trục**, quá dày với người xem lần đầu. Nên tách thành biểu đồ phễu và biểu đồ xu hướng tỷ lệ.

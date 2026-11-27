# Market Expansion Decision · Mở rộng thị trường nào trong năm tới?

**Bảng điều khiển ra quyết định mở rộng thị trường cho một nhà bán lẻ toàn cầu: quy mô × tăng trưởng × biên lợi nhuận.**

> Tác giả: **Nguyễn Thái Hoàng**
> Công cụ: CSV → Power BI (Power Query, DAX time intelligence, field parameters, map) · Dữ liệu công khai Global Superstore 2011–2014.

![Performance Overview](images/page1.png)

| Xem nhanh | |
|---|---|
| Dashboard (PDF, 5 trang) | [dashboard/Market Expansion Decision Dashboard.pdf](dashboard/Market%20Expansion%20Decision%20Dashboard.pdf) |
| File Power BI | [dashboard/Market Expansion Decision Dashboard.pbix](dashboard/Market%20Expansion%20Decision%20Dashboard.pbix) |
| Power Query (M) | [model/power-query/](model/power-query/) |
| Toàn bộ measure DAX | [model/dax-measures.md](model/dax-measures.md) |

---

## TL;DR

- **Câu hỏi của CEO:** ngân sách năm tới có hạn. Đổ thêm vào thị trường nào, sửa ở đâu trước khi mở rộng?
- **Câu trả lời:**
  - **EU và APAC là hai nơi nên mở rộng**: lớn, tăng nhanh, biên lợi nhuận trên 12%.
  - **EMEA tăng nhanh nhất (+47%) nhưng biên chỉ 5,4%**, tức là tăng mà gần như không lãi. Phải sửa giá và cơ cấu sản phẩm trước khi đổ thêm tiền.
  - **Bàn (Tables) lỗ −8,5% ở cả 4 thị trường lớn.**
- **Tự rà soát:** khi kiểm lại, tôi phát hiện 3 nhận định trong bản trình bày đầu tiên ngược với chính dữ liệu, cùng 2 lỗi model. Chi tiết ở mục 11.

---

## 1. Bối cảnh và đề bài

Một nhà bán lẻ đồ văn phòng và công nghệ, bán ở 7 thị trường (APAC, EU, US, LATAM, EMEA, Africa, Canada). Dữ liệu gồm 3 file CSV:

| File | Dòng | Nội dung |
|---|---:|---|
| `Orders.csv` | 51.290 dòng sản phẩm, 25.035 đơn | Ngày đặt / giao, khách, thị trường, vùng, sản phẩm, doanh thu, số lượng, lợi nhuận |
| `People.csv` | 13 | Agent phụ trách từng vùng |
| `Returns.csv` | 1.172 | Đơn bị trả lại |

| Người hỏi | Pain point | Câu hỏi |
|---|---|---|
| CEO | Ngân sách mở rộng có hạn, không muốn rải đều | Thị trường nào vừa lớn, vừa tăng, vừa có lãi? |
| Giám đốc sản phẩm | Doanh thu tăng nhưng lợi nhuận không theo | Nhóm hàng nào đang ăn mòn biên lợi nhuận? |
| Giám đốc bán hàng | Thưởng agent theo doanh thu | Agent nào bán nhiều mà không lãi? |

## 2. Cách tôi xử lý đề bài

1. **Biến "dashboard bán hàng" thành một quyết định:** chọn thị trường để đầu tư. Mọi biểu đồ phải phục vụ quyết định đó.
2. **Chọn khung chấm điểm trước khi vẽ:** mỗi thị trường được chấm theo 3 trục: quy mô (tỷ trọng doanh thu), tăng trưởng (2014 so với 2013) và chất lượng (biên lợi nhuận).
3. **Đi từ thị trường xuống sản phẩm và con người**, để khuyến nghị có địa chỉ cụ thể: sửa sản phẩm nào, kèm agent nào.
4. **Kiểm lại từng nhận định bằng số** trước khi đưa vào trang kết luận. Bước này lẽ ra tôi phải làm kỹ ngay từ đầu (xem mục 11).

## 3. Kinh nghiệm domain áp dụng

- **Tăng trưởng doanh thu không có biên lợi nhuận là mua doanh thu.** Thị trường tăng nhanh nhưng biên thấp thường đang giảm giá hoặc bán nhóm hàng cồng kềnh, chi phí vận chuyển cao.
- **Đồ nội thất cồng kềnh (bàn, ghế, kệ) thường có biên thấp** vì chi phí vận chuyển và hàng hỏng. Phải xem riêng, không gộp chung với văn phòng phẩm.
- **Đơn hàng khác dòng sản phẩm.** Một đơn có nhiều dòng, nên tỷ lệ trả hàng phải chia cho số đơn, không chia cho số dòng.
- **So sánh cùng kỳ chỉ có nghĩa khi đã chọn một năm.** Để bộ lọc "tất cả các năm" thì phép so cùng kỳ sẽ so 4 năm với 3 năm.

## 4. Cây vấn đề MECE

```mermaid
graph LR
  Q["Năm tới mở rộng<br/>thị trường nào?"] --> M["Thị trường<br/>(trang Market Analysis)"]
  Q --> P["Sản phẩm<br/>(trang Product Analysis)"]
  Q --> S["Con người<br/>(trang Sale Agent)"]
  M --> M1["Quy mô: tỷ trọng doanh thu"]
  M --> M2["Tăng trưởng: YoY"]
  M --> M3["Chất lượng: biên lợi nhuận"]
  P --> P1["Đóng góp doanh thu"]
  P --> P2["Nhóm hàng lỗ"]
  S --> S1["Doanh thu và biên theo agent"]
  S --> S2["Vùng chưa có người phụ trách"]
```

## 5. Metric tree

```mermaid
graph LR
  PR["Lợi nhuận<br/>1,47M"] --> RV["Doanh thu 12,64M"]
  PR --> PM["× Biên lợi nhuận 11,6%"]
  RV --> OR["Số đơn 25.035"]
  RV --> AOV["× Giá trị đơn bình quân ≈ 505"]
  OR --> CU["Khách hàng 1.590"]
  OR --> FR["× Số đơn / khách ≈ 15,7"]
  PM --> MIX["Cơ cấu nhóm hàng"]
  PM --> RT["Trả hàng 4,7% đơn"]
```

## 6. Dữ liệu và làm sạch (Power Query)

- **Orders:** promote header, ép kiểu ngày / số / chữ; bỏ cột `Postal Code` vì thiếu ở phần lớn thị trường ngoài US ([Orders.m](model/power-query/Orders.m)).
- **People, Returns:** promote header, ép kiểu ([People.m](model/power-query/People.m), [Returns.m](model/power-query/Returns.m)).
- **Calendar:** bảng ngày viết bằng DAX, phủ đúng khoảng ngày đặt hàng, có năm / quý / tháng ([Calendar.dax](model/power-query/Calendar.dax)).
- **Field parameters:** người xem tự đổi chiều phân tích (Category ↔ Sub-Category) và chỉ số (doanh thu / lợi nhuận / tỷ lệ trả hàng) ngay trên biểu đồ.

## 7. Model và DAX

Star schema: `Orders` là fact; `Calendar`, `People`, `Returns` là các bảng phụ. Time intelligence dùng `SAMEPERIODLASTYEAR` ([xem đủ](model/dax-measures.md)).

```dax
Revenue YoY% = DIVIDE ( [Total Revenue] - [LY Revenue], [LY Revenue] )

-- Dòng so sánh trên thẻ KPI: mũi tên lên/xuống
Revenue YOY Display =
VAR YoYChange = [Revenue YoY%]
VAR PercentageText = FORMAT ( ABS ( YoYChange ), "0.0%" )
RETURN IF ( YoYChange > 0, UNICHAR ( 9650 ) & " " & PercentageText,
       IF ( YoYChange < 0, UNICHAR ( 9660 ) & " " & PercentageText, "-" ) )
```

## 8. Thiết kế dashboard: storytelling, màu sắc, UI/UX

**Storytelling: kim tự tháp từ tổng thể xuống hành động.**

| Trang | Mục đích |
|---|---|
| Performance Overview | 5 KPI kèm cùng kỳ, xu hướng theo năm, thị trường, nhóm hàng |
| Market Analysis | Thị trường và vùng nào đóng góp, tăng trưởng ra sao; bảng có sparkline |
| Product Analysis | Nhóm hàng nào bán chạy, nhóm nào lỗ (bubble chart doanh thu × lợi nhuận × số đơn) |
| Sale Agent Analysis | Bảng xếp hạng agent, bản đồ vùng phụ trách, top nhóm hàng của từng agent |
| Insight & Recommendation | Kết luận và hành động |

**Màu sắc:**
- Một tông xanh lá thương hiệu, đậm cho số chính, nhạt dần cho số phụ.
- **Đỏ chỉ dành cho tỷ lệ trả hàng và chỉ số giảm**, để không bao giờ lẫn với dữ liệu thường.
- Thanh "tăng trưởng theo thị trường" dùng dải màu tuần tự đậm → nhạt theo thứ hạng.

**UI/UX:**
- Thẻ KPI có sparkline và dòng so cùng kỳ.
- Bộ lọc thị trường / vùng / năm đặt cố định ở đầu trang.
- Field parameter thay cho việc nhân bản biểu đồ.

**Điều tôi sẽ làm khác nếu làm lại:**
- Các series cùng tông xanh khó phân biệt ở biểu đồ combo. Nên giữ xám cho series phụ, chỉ tô màu cho series cần nhấn.
- Trang đầu nên có ma trận thị trường (tăng trưởng × biên lợi nhuận) để trả lời thẳng câu hỏi mở rộng.

| | |
|---|---|
| ![](images/page2.png) | ![](images/page3.png) |
| ![](images/page4.png) | ![](images/page5.png) |

## 9. Phát hiện chính (đã kiểm lại trên dữ liệu)

**Ma trận thị trường, 2014 so với 2013:**

| Thị trường | Tỷ trọng doanh thu | Tăng trưởng | Biên lợi nhuận | Định vị |
|---|---:|---:|---:|---|
| APAC | 28,4% | +24,1% | 12,2% | **Mở rộng**: lớn nhất, tăng đều, có lãi |
| EU | 23,2% | +36,8% | 12,7% | **Mở rộng**: tăng nhanh và biên tốt nhất trong nhóm lớn |
| US | 18,2% | +20,6% | 12,5% | Duy trì |
| LATAM | 17,1% | +16,2% | 10,2% | Theo dõi: tăng chậm nhất |
| EMEA | 6,4% | **+47,4%** | **5,4%** | **Sửa trước khi mở rộng** |
| Africa | 6,2% | +23,6% | 11,3% | Duy trì |
| Canada | 0,5% | +20,9% | 26,6% | Quá nhỏ để ưu tiên dù biên cao |

Toàn công ty: doanh thu 12,64M, lợi nhuận 1,47M, biên 11,6%, tăng trưởng 2014 là +26,3%.

**Sản phẩm:**
- Bốn nhóm Phones, Copiers, Chairs, Bookcases chiếm khoảng 50% doanh thu.
- **Tables lỗ 64K (biên −8,5%)**, lỗ ở US, APAC, EU và LATAM.
- Copiers có biên 17,1%, cao hơn Phones (12,7%).

**Con người:**
- Anna Andreadi (2,82M) và Chuck Magee (1,60M) dẫn đầu doanh thu.
- **Alejandro Ballentine (Đông Nam Á) tăng +43% nhưng biên chỉ 2%**, cùng mẫu hình "tăng mà không lãi" như EMEA.

## 10. Khuyến nghị

| # | Hành động | Đo bằng |
|---|---|---|
| 1 | Dồn ngân sách mở rộng vào **EU và APAC** | Doanh thu và biên của hai thị trường |
| 2 | **EMEA:** rà lại chiết khấu và cơ cấu nhóm hàng trước khi tăng đầu tư | Biên EMEA tiến về mức chung 11–12% |
| 3 | **Tables:** điều chỉnh giá và phí vận chuyển, hoặc thu hẹp ở thị trường lỗ nặng | Biên nhóm Tables ≥ 0 |
| 4 | Gắn thưởng agent với **lợi nhuận**, không chỉ doanh thu; kèm cặp riêng vùng Đông Nam Á | Biên lợi nhuận theo agent |
| 5 | **Gán người phụ trách EMEA** (hiện 806K doanh thu chưa có agent) | Doanh thu chưa có người phụ trách = 0 |

## 11. Tự rà soát: những gì tôi sửa khi xem lại

Đây là phần tôi coi trọng nhất. Khi dựng lại câu chuyện, tôi đối chiếu từng nhận định cũ với dữ liệu:

| Nhận định ở bản đầu | Kiểm lại | Kết luận |
|---|---|---|
| "APAC và LATAM tăng YoY mạnh nhất; EMEA thấp hơn trung bình" | EMEA +47% và EU +37% dẫn đầu; LATAM +16% thấp nhất. Chính biểu đồ trên trang 1 cũng cho thấy điều này | Sai, đã sửa |
| "Phones và Copiers đóng góp hơn 50% doanh thu" | 13,5% + 11,9% = 25,4% | Sai, đã sửa |
| "Phones có biên lợi nhuận cao hơn Copiers" | Phones 12,7% < Copiers 17,1% | Sai, đã sửa |

**Lỗi model:**
- **Bảng People ghi "AMEA", bảng Orders ghi "EMEA".** Hai bảng không khớp nhau, nên 806K doanh thu EMEA không gắn được với agent nào. Agent của vùng này hiện bằng 0.
- **"Total Orders" = SUM(Quantity)** thực ra là số sản phẩm bán ra (178K), không phải số đơn (25.035). Kéo theo đó **AOV** thành giá bình quân một sản phẩm.
- **Return Rate chia số đơn bị trả cho số dòng sản phẩm.** Số đúng là 1.172 / 25.035 = **4,7%**, không phải 2,3%.
- **Thẻ KPI so cùng kỳ khi bộ lọc năm để "All"** là so 4 năm với 3 năm, nên ra "+51,5%" không có ý nghĩa. Nên mặc định chọn năm gần nhất.

Bài học tôi rút ra: **dashboard đúng chưa chắc kết luận đúng**. Mọi câu kết luận phải được kiểm lại trên số trước khi trình bày.

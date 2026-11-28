# Market Expansion Decision · Mở rộng thị trường nào trong năm tới?

> Tác giả: **Nguyễn Thái Hoàng** · CSV → Power BI (Power Query, DAX time intelligence, field parameters) · Dữ liệu công khai Global Superstore 2011–2014.

![Performance Overview](images/page1.png)

| Xem nhanh | |
|---|---|
| Dashboard (PDF, 5 trang) | [dashboard/Market Expansion Decision Dashboard.pdf](dashboard/Market%20Expansion%20Decision%20Dashboard.pdf) |
| File Power BI | [dashboard/Market Expansion Decision Dashboard.pbix](dashboard/Market%20Expansion%20Decision%20Dashboard.pbix) |
| Power Query và DAX | [model/](model/) |

> PDF và pbix là bản gốc. Ba nhận định trên trang Insight của bản gốc đã được sửa: xem mục cuối.

## TL;DR

- **Câu hỏi của CEO:** ngân sách có hạn, đổ thêm vào thị trường nào?
- **Trả lời:**
  - Mở rộng **EU và APAC**: lớn, tăng nhanh, biên trên 12%.
  - **EMEA tăng nhanh nhất (+47%) nhưng biên chỉ 5,4%.** Cần sửa giá và cơ cấu hàng trước khi đầu tư thêm.
  - **Tables lỗ (biên −8,5%)** ở cả 4 thị trường lớn.

## Đề bài và cách tiếp cận

| Người hỏi | Pain point |
|---|---|
| CEO | Không muốn rải ngân sách đều cho 7 thị trường |
| Giám đốc sản phẩm | Doanh thu tăng nhưng lợi nhuận không theo |
| Giám đốc bán hàng | Thưởng agent theo doanh thu, không biết ai bán mà không lãi |

Mỗi thị trường được chấm theo 3 trục: **quy mô × tăng trưởng × biên lợi nhuận**. Sau đó đi từ thị trường xuống sản phẩm và agent, để mỗi khuyến nghị có địa chỉ cụ thể.

```mermaid
graph LR
  Q["Năm tới mở rộng<br/>thị trường nào?"] --> M["Thị trường"]
  Q --> P["Sản phẩm"]
  Q --> S["Agent"]
  M --> M1["Quy mô · Tăng trưởng · Biên"]
  P --> P1["Nhóm hàng lỗ"]
  S --> S1["Doanh thu và biên theo agent"]
```

**Metric tree:** Lợi nhuận 1,47M = Doanh thu 12,64M × Biên 11,6%; Doanh thu = 25.035 đơn × giá trị đơn ≈ 505.

## Dữ liệu và model

- 3 file CSV: Orders (51.290 dòng, 25.035 đơn), People (13), Returns (1.172).
- Power Query: ép kiểu, bỏ `Postal Code` (thiếu ngoài US). Bảng ngày viết bằng DAX.
- Star schema, `Orders` là fact. Field parameter cho phép đổi chiều phân tích và chỉ số ngay trên biểu đồ.

## Dashboard

5 trang theo hình kim tự tháp: Tổng quan → Thị trường → Sản phẩm → Agent → Kết luận. Một tông xanh lá cho dữ liệu, **đỏ chỉ dùng cho trả hàng và chỉ số giảm**.

| | |
|---|---|
| ![](images/page2.png) | ![](images/page3.png) |
| ![](images/page4.png) | ![](images/page5.png) |

## Phát hiện (2014 so với 2013)

| Thị trường | Tỷ trọng | Tăng trưởng | Biên | Định vị |
|---|---:|---:|---:|---|
| APAC | 28,4% | +24,1% | 12,2% | **Mở rộng** |
| EU | 23,2% | +36,8% | 12,7% | **Mở rộng** |
| US | 18,2% | +20,6% | 12,5% | Duy trì |
| LATAM | 17,1% | +16,2% | 10,2% | Theo dõi |
| EMEA | 6,4% | **+47,4%** | **5,4%** | **Sửa trước khi mở rộng** |
| Africa | 6,2% | +23,6% | 11,3% | Duy trì |
| Canada | 0,5% | +20,9% | 26,6% | Quá nhỏ |

- **Tables lỗ 64K**; Copiers có biên 17,1%, cao hơn Phones (12,7%).
- **Alejandro Ballentine (Đông Nam Á) tăng +43% nhưng biên chỉ 2%**, cùng mẫu hình với EMEA.

## Khuyến nghị

1. Dồn ngân sách mở rộng vào **EU và APAC**.
2. **EMEA:** rà chiết khấu và cơ cấu nhóm hàng; mục tiêu biên về 11–12%.
3. **Tables:** chỉnh giá và phí vận chuyển, hoặc thu hẹp ở thị trường lỗ nặng.
4. Thưởng agent theo **lợi nhuận**, không chỉ doanh thu.
5. Gán người phụ trách EMEA (806K doanh thu chưa có agent).

## Tự rà soát

| Bản gốc | Kiểm lại |
|---|---|
| "APAC và LATAM tăng mạnh nhất" | EMEA (+47%) và EU (+37%) dẫn đầu; LATAM thấp nhất |
| "Phones + Copiers > 50% doanh thu" | Thực tế 25,4% |
| "Phones biên cao hơn Copiers" | Ngược lại: 12,7% < 17,1% |

Lỗi model: People ghi "AMEA", Orders ghi "EMEA" nên 806K không gắn được agent; "Total Orders" đang là SUM(Quantity); tỷ lệ trả hàng đúng là **4,7%** (chia theo đơn), không phải 2,3%.

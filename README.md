# Portfolio BI · Nguyễn Thái Hoàng

**Data / BI Analyst** · Lending & Fintech · SQL · Power BI · Data storytelling

Mỗi dự án đi trọn một mạch, từ câu hỏi của lãnh đạo đến khuyến nghị có người chịu trách nhiệm:

> **Pain point** → **Cây vấn đề MECE** → **Metric tree** → **Làm sạch dữ liệu** → **Model & DAX** → **Dashboard** → **Nhận định & khuyến nghị**

---

## Sản phẩm

| | |
|:---:|:---:|
| [![PawnCo](01-pawnco-lending-analytics/images/page1.png)](01-pawnco-lending-analytics/) | [![Market Expansion](02-market-expansion-decision/images/page1.png)](02-market-expansion-decision/) |
| **[01 · PawnCo Lending Analytics](01-pawnco-lending-analytics/)** ⭐ dự án chính | **[02 · Market Expansion Decision](02-market-expansion-decision/)** |
| Danh mục cầm đồ tăng 68%: có an toàn và có lãi không? SQL warehouse 26 kiểm thử → 198 measure → dashboard 7 trang (roll rate, LGD, cây chỉ số) | Năm tới mở rộng thị trường nào? Ma trận quy mô × tăng trưởng × biên; EMEA tăng 47% nhưng biên chỉ 5,4% |
| `SQL Server` `T-SQL` `Power BI PBIP` `DAX` | `Power Query` `DAX time intelligence` `Field parameters` |
| [![Game](03-game-analysis/images/page1.png)](03-game-analysis/) | [![Outbound](04-outbound-telesales/images/page1.png)](04-outbound-telesales/) |
| **[03 · Game Analysis](03-game-analysis/)** | **[04 · Outbound Telesales](04-outbound-telesales/)** |
| 3.346 người chơi nhưng 8 người tạo 75% doanh thu; retention D1–D14, doanh thu theo tuổi người chơi | Lead rơi ở khâu nào? Chỉ 23% khách nhấc máy đi tới trao đổi tích cực; tỷ lệ kích hoạt giữa các agent chênh 4 lần |
| `Excel` `Power Query` `Cohort` `Retention` | `Power BI Service` `Live connection` `Funnel` |

**Mỗi thư mục dự án gồm:**

| Thành phần | Nội dung |
|---|---|
| `README.md` | Câu chuyện đầy đủ: đề bài, cách làm, phát hiện, khuyến nghị |
| `dashboard/` | PDF xem nhanh và file Power BI |
| `images/` | Ảnh từng trang dashboard |
| `sql/` · `model/` · `powerbi/` | Code SQL, Power Query, DAX |

---

## Cách tôi làm một dự án BI

1. **Viết lại yêu cầu thành câu hỏi kinh doanh.** Trước khi chạm vào dữ liệu, tôi xác định người xem là ai, họ đang đau ở đâu và cần ra quyết định gì.
2. **Tách vấn đề theo MECE.** Mỗi nhánh của cây vấn đề trả lời bằng một nhóm chỉ số, không có hai nhánh chồng lên nhau.
3. **Dựng metric tree và khóa định nghĩa.** Thống nhất mẫu số, thời điểm đo và trường hợp loại trừ trước khi viết DAX; phác trước những gì cần hiển thị.
4. **Làm sạch có nhật ký, đối soát bằng nguồn độc lập.** Không đưa số lên dashboard khi chưa khớp với một nguồn thứ hai.

---

<sub>© Nguyễn Thái Hoàng · Dữ liệu trong các dự án là dữ liệu mô phỏng, dựng lại từ những công việc tôi từng làm (bao gồm các dự án freelance).</sub>

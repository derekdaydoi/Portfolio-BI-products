/* =====================================================================
   run_all.sql   Build toàn bộ warehouse theo đúng thứ tự.
   SSMS: bật Query → SQLCMD Mode, sửa đường dẫn ở dòng :setvar bên dưới cho đúng máy bạn, rồi F5.
   Dòng lệnh (sau khi sửa :setvar): sqlcmd -S localhost -E -I -b -i run_all.sql
   :on error exit  -> lỗi ở bước nào thì dừng ngay ở bước đó.
   ===================================================================== */
:on error exit
:setvar repo "C:\PawnCo_Lab\pawnco-lending-warehouse\sql"
:r $(repo)\00_schemas.sql
:r $(repo)\10_clean_core.sql
:r $(repo)\11_clean_payment.sql
:r $(repo)\12_clean_application.sql
:r $(repo)\13_clean_collection.sql
:r $(repo)\14_clean_loan_month.sql
:r $(repo)\15_clean_campaign.sql
:r $(repo)\20_dims.sql
:r $(repo)\30_facts.sql
:r $(repo)\35_facts_risk.sql
:r $(repo)\40_tests.sql

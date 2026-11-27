let
    Source = Csv.Document(File.Contents("C:\Users\Admin\Desktop\PBI-P2-DATASET\Orders.csv"),[Delimiter=",", Columns=20, Encoding=65001, QuoteStyle=QuoteStyle.None]),
    #"Promoted Headers" = Table.PromoteHeaders(Source, [PromoteAllScalars=true]),
    #"Changed Type" = Table.TransformColumnTypes(#"Promoted Headers",{{"Order ID", type text}, {"Order Date", type date}, {"Ship Date", type date}, {"Ship Mode", type text}, {"Customer ID", type text}, {"Customer Name", type text}, {"Segment", type text}, {"City", type text}, {"State", type text}, {"Country", type text}, {"Postal Code", Int64.Type}, {"Market", type text}, {"Region", type text}, {"Product ID", type text}, {"Category", type text}, {"Sub-Category", type text}, {"Product Name", type text}, {"Sales", type number}, {"Quantity", Int64.Type}, {"Profit", type number}}),
    #"Changed Type1" = Table.TransformColumnTypes(#"Changed Type",{{"Postal Code", type text}}),
    #"Removed Columns" = Table.RemoveColumns(#"Changed Type1",{"Postal Code"})
in
    #"Removed Columns"

# 03_sql_analysis.R
# Loads the stockout events into a SQLite database and runs every query in
# sql/stockout_analysis.sql, saving each result to output/tables/.

library(DBI)
library(data.table)

con <- dbConnect(RSQLite::SQLite(), "output/walmart_stockouts.sqlite")
dbWriteTable(con, "stockout_events",
             fread("output/tables/stockout_events.csv")[, .(item_id, dept_id, cat_id, store_id, state_id,
               start_date = as.character(start_date), end_date = as.character(end_date),
               year, month, gap_days, baseline_units, lost_units, lost_revenue, avg_price, near_event)],
             overwrite = TRUE)
dbWriteTable(con, "product_store_revenue", fread("output/tables/product_store_revenue.csv"), overwrite = TRUE)

sql    <- paste(readLines("sql/stockout_analysis.sql"), collapse = "\n")
blocks <- strsplit(sql, "-- name: ")[[1]][-1]
for (b in blocks) {
  name  <- sub("\n.*", "", b)
  query <- sub("^[^\n]*\n", "", b)
  res   <- dbGetQuery(con, query)
  fwrite(res, file.path("output/tables", paste0("sql_", name, ".csv")))
  cat("\n==", name, "==\n"); print(res)
}
dbDisconnect(con)

# 01_prepare_data.R
# Loads the Walmart M5 sales, price and calendar files and builds:
#   - a sales matrix (one row per product-store, one column per day)
#   - a matching daily price matrix
#   - a list of store-closure days (days when a whole store sold nothing)
# Run from the project root: Rscript R/01_prepare_data.R

library(data.table)

data_dir <- "data/m5"
dir.create("output/tmp", showWarnings = FALSE, recursive = TRUE)

calendar <- fread(file.path(data_dir, "calendar.csv"))
calendar[, day := .I]                                  # d_1 ... d_1969
sales    <- fread(file.path(data_dir, "sales_train_evaluation.csv"))
prices   <- fread(file.path(data_dir, "sell_prices.csv"))

id_cols  <- c("item_id", "dept_id", "cat_id", "store_id", "state_id")
day_cols <- grep("^d_", names(sales), value = TRUE)
n_days   <- length(day_cols)                           # 1,941 days
calendar <- calendar[day <= n_days]

items <- sales[, ..id_cols]
items[, series := .I]
units <- as.matrix(sales[, ..day_cols])
storage.mode(units) <- "integer"
rm(sales); gc()

# Daily price matrix: prices are weekly, and a missing price means the
# product was not offered in that store that week.
weeks <- sort(unique(calendar$wm_yr_wk))
prices[items, series := i.series, on = .(store_id, item_id)]
prices[, week_idx := match(wm_yr_wk, weeks)]
prices <- prices[!is.na(series) & !is.na(week_idx)]    # drop weeks after the sales history ends
week_price <- matrix(NA_real_, nrow(items), length(weeks))
week_price[cbind(prices$series, prices$week_idx)] <- prices$sell_price
day_week_idx <- match(calendar$wm_yr_wk, weeks)
price <- week_price[, day_week_idx]
rm(prices, week_price); gc()

# Store-closure days: a store with zero total sales that day (e.g. Christmas)
store_ids   <- sort(unique(items$store_id))
store_total <- sapply(store_ids, function(s) colSums(units[items$store_id == s, , drop = FALSE]))
closed      <- store_total == 0                        # days x stores
closed[format(calendar$date, "%m-%d") == "12-25", ] <- TRUE   # Christmas: stores closed

saveRDS(list(items = items, units = units, price = price, calendar = calendar,
             closed = closed, store_ids = store_ids),
        "output/tmp/prepared.rds")

cat("Products x stores:", nrow(items), "\n")
cat("Days:", n_days, "from", format(min(calendar$date)), "to", format(max(calendar$date)), "\n")
cat("Store-closure days found:", sum(closed), "\n")
cat("Total revenue in the data: $", format(round(sum(units * price, na.rm = TRUE)), big.mark = ","), "\n")

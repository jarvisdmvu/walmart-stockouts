# 04_forecast_reorder.R
# For the "priority list" (the 10% of product-stores behind about half of the
# lost revenue), this script:
#   1. rebuilds true demand: days inside a stockout show zero sales, but people
#      still wanted the product, so those days are filled in from the days around them
#   2. tests two forecasting methods on the last 28 days the model never saw:
#        - seasonal naive: "same day last week"
#        - ETS (exponential smoothing with a weekly pattern, additive form)
#   3. sets a reorder point and safety stock for each product-store
#        reorder point = expected demand over the lead time
#                        + safety stock (z x forecast error x sqrt(lead time))
#      with a 7-day lead time and a 95% service level (z = 1.645). Both are
#      assumptions, stated in the README, and easy to change below.

library(data.table)
library(forecast)

p  <- readRDS("output/tmp/prepared.rds")
ev <- fread("output/tables/stockout_events.csv")
units <- p$units; price <- p$price
n_days <- ncol(units)

lead_time <- 7
z         <- qnorm(0.95)
test_len  <- 28
train_len <- 365

# Priority list: worst 10% of affected product-stores by lost revenue
ps <- ev[, .(lost_revenue = sum(lost_revenue), events = .N), by = .(series, item_id, store_id, dept_id)]
setorder(ps, -lost_revenue)
priority <- ps[seq_len(ceiling(.N * 0.10))]

wape <- function(actual, fc) sum(abs(actual - fc)) / sum(actual)

res <- vector("list", nrow(priority))
for (i in seq_len(nrow(priority))) {
  s <- priority$series[i]
  demand <- as.numeric(units[s, ])
  # remove stockout days and closures so the model learns demand, not empty shelves
  se <- ev[series == s]
  for (k in seq_len(nrow(se))) demand[se$start_day[k]:se$end_day[k]] <- NA
  demand[p$closed[, match(priority$store_id[i], p$store_ids)]] <- NA
  y <- ts(demand[(n_days - test_len - train_len + 1):n_days], frequency = 7)
  y <- na.interp(y)
  train <- subset(y, end = train_len)
  test  <- as.numeric(subset(y, start = train_len + 1))

  snaive_fc <- as.numeric(snaive(train, h = test_len)$mean)
  fit       <- ets(train, additive.only = TRUE)
  ets_fc    <- pmax(as.numeric(forecast(fit, h = test_len)$mean), 0)

  # reorder point from the model refit on all recent data
  fit_all  <- ets(y, additive.only = TRUE)
  next_fc  <- pmax(as.numeric(forecast(fit_all, h = lead_time)$mean), 0)
  sigma    <- sd(residuals(fit_all), na.rm = TRUE)
  safety   <- z * sigma * sqrt(lead_time)

  res[[i]] <- data.table(series = s,
    test_actual = sum(test), snaive_abs_err = sum(abs(test - snaive_fc)), ets_abs_err = sum(abs(test - ets_fc)),
    ets_model = fit$method,
    avg_daily_demand = mean(tail(as.numeric(y), 28)),
    lead_time_demand = sum(next_fc), safety_stock = safety,
    reorder_point = sum(next_fc) + safety,
    price = tail(na.omit(price[s, ]), 1))
}
fc <- rbindlist(res)
out <- merge(priority, fc, by = "series")
setorder(out, -lost_revenue)
out[, `:=`(lead_time_demand = round(lead_time_demand, 1), safety_stock = round(safety_stock, 1),
           reorder_point = ceiling(reorder_point), avg_daily_demand = round(avg_daily_demand, 1))]
fwrite(out[, .(item_id, store_id, dept_id, stockout_events = events, lost_revenue = round(lost_revenue),
               avg_daily_demand, lead_time_demand, safety_stock, reorder_point, ets_model)],
       "output/tables/priority_reorder_points.csv")

acc <- data.table(method = c("Seasonal naive (same day last week)", "ETS with weekly pattern"),
                  WAPE = c(sum(fc$snaive_abs_err), sum(fc$ets_abs_err)) / sum(fc$test_actual))
acc[, WAPE_pct := round(100 * WAPE, 1)]
fwrite(acc, "output/tables/forecast_accuracy.csv")

cat("Priority product-stores:", nrow(priority), "\n")
cat("Share of all lost revenue they cause:", round(100 * sum(priority$lost_revenue) / sum(ps$lost_revenue), 1), "%\n")
print(acc)
cat("Error reduction vs seasonal naive:", round(100 * (1 - acc$WAPE[2] / acc$WAPE[1]), 1), "%\n")
print(head(out[, .(item_id, store_id, lost_revenue = round(lost_revenue), avg_daily_demand, safety_stock, reorder_point)], 10))

# 02_detect_stockouts.R
# Finds likely stockouts: a product that normally sells steadily in a store
# suddenly sells nothing for several days in a row, then starts selling again.
#
# Rule used (stated in the README):
#   * baseline = average daily units over the 28 open days before the gap
#   * the product must be a steady seller before the gap: at least 1 unit a day
#     on average, with sales on at least 80% of those 28 days
#   * the product must be on sale in that store (it has a listed price) for the whole gap
#   * the gap must last 2 to 28 days (longer gaps are more likely a product being
#     dropped or rotated out than an empty shelf), must end (sales resume), and is not the
#     product's launch period or a store-closure day (e.g. Christmas)
#   * sales must recover after the gap: the 7 open days after it average at least
#     half the baseline (so a product that is being phased out is not counted)
#   * the gap must be very unlikely to happen by chance: if daily sales follow a
#     Poisson pattern at the baseline rate, P(no sales for the whole gap) < 0.1%
#     (i.e. baseline x gap length > 6.9 expected units)
# Lost units = baseline x gap length. Lost revenue = lost units x the price that week.

library(data.table)
p <- readRDS("output/tmp/prepared.rds")
items <- p$items; units <- p$units; price <- p$price; cal <- p$calendar
n_days <- ncol(units)
store_col <- match(items$store_id, p$store_ids)

min_gap   <- 2
max_gap   <- 28
min_base  <- 1
min_share <- 0.8
recovery  <- 0.5
window    <- 28
threshold <- -log(0.001)          # 6.9 expected units

events <- vector("list", nrow(items))
for (s in seq_len(nrow(items))) {
  x <- units[s, ]
  first_sale <- which(x > 0)[1]
  if (is.na(first_sale)) next
  open <- !p$closed[, store_col[s]]
  # zero runs among open days only
  idx <- which(open)
  xo  <- x[idx]
  r   <- rle(xo == 0)
  ends   <- cumsum(r$lengths)
  starts <- ends - r$lengths + 1
  keep <- r$values & r$lengths >= min_gap & r$lengths <= max_gap & ends < length(xo)
  if (!any(keep)) next
  out <- NULL
  for (k in which(keep)) {
    st <- starts[k]; en <- ends[k]
    if (idx[st] <= first_sale || st <= window) next
    hist <- xo[(st - window):(st - 1)]
    base <- mean(hist)
    if (base < min_base || mean(hist > 0) < min_share) next
    L <- en - st + 1
    if (en + 7 > length(xo) || mean(xo[(en + 1):(en + 7)]) < recovery * base) next
    if (base * L <= threshold) next
    days <- idx[st:en]
    pr <- price[s, days]
    if (anyNA(pr)) next                       # not offered that week: not a stockout
    out <- rbind(out, data.table(series = s, start_day = idx[st], end_day = idx[en],
                                 gap_days = L, baseline_units = base,
                                 lost_units = base * L, lost_revenue = sum(base * pr),
                                 avg_price = mean(pr)))
  }
  events[[s]] <- out
}
ev <- rbindlist(events)
ev <- cbind(items[ev$series, .(item_id, dept_id, cat_id, store_id, state_id)], ev)
ev[, start_date := cal$date[start_day]]
ev[, end_date := cal$date[end_day]]
ev[, year := year(start_date)]
ev[, month := month(start_date)]

# Was there a holiday or event within the gap or the 7 days before it?
ev_days <- cal[!is.na(event_name_1), .(day, event_name_1)]
ev[, near_event := sapply(seq_len(.N), function(i) {
  e <- ev_days[day >= start_day[i] - 7 & day <= end_day[i], event_name_1]
  if (length(e)) e[1] else NA_character_ })]

# Revenue actually earned, per product-store, for context
rev <- rowSums(units * price, na.rm = TRUE)
items[, revenue := rev]
items[, units_sold := rowSums(units)]

fwrite(ev, "output/tables/stockout_events.csv")
fwrite(items[, .(item_id, dept_id, cat_id, store_id, state_id, units_sold, revenue)],
       "output/tables/product_store_revenue.csv")

years <- n_days / 365.25
cat("Likely stockout events:", nrow(ev), "\n")
cat("Product-store combinations affected:", uniqueN(ev$series), "of", nrow(items), "\n")
cat("Estimated lost revenue: $", format(round(sum(ev$lost_revenue)), big.mark = ","), "\n")
cat("Per year: $", format(round(sum(ev$lost_revenue) / years), big.mark = ","), "\n")
cat("As % of actual revenue:", round(100 * sum(ev$lost_revenue) / sum(rev), 2), "%\n")
cat("Median gap length:", median(ev$gap_days), "days\n")

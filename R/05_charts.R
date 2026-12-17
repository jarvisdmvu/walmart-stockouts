# 05_charts.R
# Makes the charts used in the README and the dashboard.

library(data.table)
library(ggplot2)
library(scales)
library(forecast)

dir.create("output/charts", showWarnings = FALSE)
blue <- "#1f5fa8"; red <- "#c0392b"; grey <- "#9aa5b1"
theme_set(theme_minimal(base_size = 13) +
          theme(plot.title = element_text(face = "bold"), panel.grid.minor = element_blank(),
                plot.title.position = "plot"))
save <- function(p, f, w = 9, h = 5.5) ggsave(file.path("output/charts", f), p, width = w, height = h, dpi = 150, bg = "white")

ev    <- fread("output/tables/stockout_events.csv")
store <- fread("output/tables/sql_by_store.csv")
dept  <- fread("output/tables/sql_by_department.csv")

# 1. Lost revenue by store
store[, label := paste0(lost_pct_of_revenue, "%  ($", round(lost_revenue / 1000), "K)")]
p1 <- ggplot(store, aes(reorder(store_id, lost_pct_of_revenue), lost_pct_of_revenue, fill = state_id)) +
  geom_col(width = 0.7) + geom_text(aes(label = label), hjust = -0.05, size = 3.6) + coord_flip() +
  scale_y_continuous(labels = function(x) paste0(x, "%"), expand = expansion(mult = c(0, 0.35))) +
  scale_fill_manual(values = c(CA = "#1f5fa8", TX = "#e67e22", WI = "#27ae60")) +
  labs(title = "Share of revenue lost to likely stockouts, by store",
       subtitle = "Walmart, 10 stores, Jan 2011 to May 2016", x = NULL, y = "Lost revenue as % of actual revenue", fill = "State")
save(p1, "01_lost_revenue_by_store.png")

# 2. Lost revenue by department
dept[, label := paste0("$", round(lost_revenue / 1000), "K (", lost_pct_of_revenue, "%)")]
p2 <- ggplot(dept, aes(reorder(dept_id, lost_revenue), lost_revenue)) +
  geom_col(fill = blue, width = 0.7) + geom_text(aes(label = label), hjust = -0.05, size = 3.6) + coord_flip() +
  scale_y_continuous(labels = dollar_format(scale = 1e-6, suffix = "M"), expand = expansion(mult = c(0, 0.3))) +
  labs(title = "Food departments lose the most to empty shelves",
       subtitle = "Estimated lost revenue by department (share of that department's revenue in brackets)",
       x = NULL, y = "Estimated lost revenue")
save(p2, "02_lost_revenue_by_department.png")

# 3. What a stockout looks like: the costliest 1-2 week gap in the data
p <- readRDS("output/tmp/prepared.rds")
top <- ev[gap_days >= 7 & gap_days <= 14][order(-lost_revenue)][1]
s <- top$series
win <- (top$start_day - 35):(top$end_day + 21)
df <- data.table(date = p$calendar$date[win], units = p$units[s, win])
p3 <- ggplot(df, aes(date, units)) +
  annotate("rect", xmin = p$calendar$date[top$start_day] - 0.5, xmax = p$calendar$date[top$end_day] + 0.5,
           ymin = -Inf, ymax = Inf, fill = red, alpha = 0.15) +
  geom_col(fill = blue, width = 0.8) +
  geom_hline(yintercept = top$baseline_units, linetype = "dashed", colour = red) +
  annotate("label", x = min(df$date), y = top$baseline_units, hjust = 0, colour = red, size = 3.6, label.size = 0, fill = "white",
           label = paste0("Normal demand: ~", round(top$baseline_units), " units a day")) +
  annotate("text", x = mean(p$calendar$date[c(top$start_day, top$end_day)]), y = max(df$units) * 0.95, colour = red,
           size = 3.8, fontface = "bold", label = paste0(top$gap_days, " days of zero sales")) +
  labs(title = "What a likely stockout looks like",
       subtitle = paste0("Product ", top$item_id, " at store ", top$store_id, ". Steady sales, then nothing, then straight back to normal.\nEstimated lost revenue in this gap: $",
                         format(round(top$lost_revenue), big.mark = ",")),
       x = NULL, y = "Units sold per day")
save(p3, "03_example_stockout.png")

# 4. Concentration: a small share of product-stores causes most of the loss
ps <- ev[, .(lost = sum(lost_revenue)), by = .(item_id, store_id)][order(-lost)]
ps[, `:=`(pct_ps = 100 * .I / .N, pct_lost = 100 * cumsum(lost) / sum(lost))]
mark <- ps[which.min(abs(pct_ps - 10))]
p4 <- ggplot(ps, aes(pct_ps, pct_lost)) + geom_line(colour = blue, linewidth = 1.2) +
  geom_point(data = mark, colour = red, size = 3) +
  annotate("text", x = mark$pct_ps + 3, y = mark$pct_lost - 4, hjust = 0, size = 3.8,
           label = paste0("The worst 10% of product-stores\ncause ", round(mark$pct_lost), "% of the lost revenue")) +
  scale_x_continuous(labels = function(x) paste0(x, "%")) + scale_y_continuous(labels = function(x) paste0(x, "%")) +
  labs(title = "Fix a short list, recover half the loss",
       subtitle = paste0(format(nrow(ps), big.mark = ","), " product-store combinations had at least one likely stockout"),
       x = "Product-stores, worst first", y = "Cumulative share of lost revenue")
save(p4, "04_concentration.png")

# 5. Forecast test: the model vs "same day last week" on 28 days it never saw,
#    for the #1 product-store on the priority list
pr1 <- fread("output/tables/priority_reorder_points.csv")[1]
s <- p$items[item_id == pr1$item_id & store_id == pr1$store_id, series]
dm <- as.numeric(p$units[s, ])
for (k in which(ev$series == s)) dm[ev$start_day[k]:ev$end_day[k]] <- NA
dm[p$closed[, match(pr1$store_id, p$store_ids)]] <- NA
n <- length(dm)
y <- na.interp(ts(dm[(n - 28 - 365 + 1):n], frequency = 7))
train <- subset(y, end = 365); test <- as.numeric(subset(y, start = 366))
fc_e <- pmax(as.numeric(forecast(ets(train, additive.only = TRUE), h = 28)$mean), 0)
fc_n <- as.numeric(snaive(train, h = 28)$mean)
d5 <- rbind(data.table(date = tail(p$calendar$date, 28), value = test, series = "Actual demand"),
            data.table(date = tail(p$calendar$date, 28), value = fc_e, series = "ETS forecast"),
            data.table(date = tail(p$calendar$date, 28), value = fc_n, series = "Same day last week"))
p5 <- ggplot(d5, aes(date, value, colour = series, linetype = series)) + geom_line(linewidth = 1) +
  scale_colour_manual(values = c("Actual demand" = "black", "ETS forecast" = blue, "Same day last week" = grey)) +
  scale_linetype_manual(values = c("Actual demand" = "solid", "ETS forecast" = "solid", "Same day last week" = "dashed")) +
  labs(title = "Forecast test on 28 days the model never saw",
       subtitle = paste0(pr1$item_id, " at ", pr1$store_id, " (#1 on the priority list), April to May 2016"), x = NULL, y = "Units per day", colour = NULL, linetype = NULL) +
  theme(legend.position = "top")
save(p5, "05_forecast_test.png")

# 6. Gap length
gl <- fread("output/tables/sql_gap_length.csv")
gl[, gap_length := factor(gap_length, levels = gap_length)]
p6 <- ggplot(gl, aes(gap_length, lost_revenue)) + geom_col(fill = blue, width = 0.6) +
  geom_text(aes(label = paste0(format(stockout_events, big.mark = ","), " events")), vjust = -0.5, size = 3.6) +
  scale_y_continuous(labels = dollar_format(scale = 1e-6, suffix = "M"), expand = expansion(mult = c(0, 0.15))) +
  labs(title = "Most stockouts are short, but the long ones are expensive",
       subtitle = "Estimated lost revenue by how long the shelf stayed empty", x = "Length of the gap", y = "Estimated lost revenue")
save(p6, "06_gap_length.png")

cat("Charts saved to output/charts\n")

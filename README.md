# How much does a retailer lose to empty shelves?

**Walmart store sales data · SQL, R, Excel**

A product that isn't on the shelf never shows up as a loss in a sales report. It just looks like a quiet day. I wanted to find out how much those quiet days actually cost, where they happen, and what a store team could do about them.

## What I found

Across the 10 Walmart stores in this dataset (3,049 products, 2011 to 2016):

- **About 56,000 likely stockouts**, costing an estimated **$2.9 million in lost sales**, around **$550,000 a year**, or 1.5% of revenue.
- **Half of that loss came from just 10% of products** (1,007 product-store combinations). A short priority list covers most of the problem.
- **Food departments were hit hardest**, losing about 1.9% of their sales, compared with under 1% in hobbies.
- **The worst store lost almost twice the share of the best one** (1.9% against 1.1% of revenue). Matching the best store would recover about **$166,000 a year**.
- **Seven products ran out in all 10 stores**. That points to a supplier or warehouse problem, not a store problem.

![A likely stockout](output/charts/03_example_stockout.png)

## What I'd recommend

1. **Start with the priority list.** Fixing 10% of products addresses half the lost sales.
2. **Take the seven chain-wide products to the supplier team.** A store-by-store fix won't solve them.
3. **Learn from the best store** (CA_4) and use it as the benchmark for ordering and shelf checks.
4. **Order based on demand, not past sales.** When a shelf is empty, sales drop to zero, and a system that copies past sales will keep ordering too little.

![Lost revenue by store](output/charts/01_lost_revenue_by_store.png)

## The tool for the store team

**[Walmart_Restock_Planner.xlsx](Walmart_Restock_Planner.xlsx)** lists the priority products with their normal daily demand, safety stock and reorder point. Change the lead time or service level and every reorder point updates. Type in today's stock and the sheet says **Order now** when it's time to reorder. A second tab compares the stores.

## How I used each tool

- **SQL:** to break the results down by store, state, department and product, and rank the worst cases.
- **R:** to work through 59 million daily sales records, find the stockout pattern, and forecast demand.
- **Excel:** to turn the results into a planner a manager could use day to day.

---

## For analysts: how it works

**Finding likely stockouts.** The data has sales, not inventory, so I looked for the pattern an empty shelf leaves. A gap counts only if all of these are true:

1. The product was a steady seller, averaging at least 1 unit a day and selling on at least 80% of the previous 28 days.
2. It then sold nothing for 2 to 28 days. Longer gaps are more likely a product being dropped.
3. At its normal rate, a gap that long had less than a 0.1% chance of happening by chance (Poisson).
4. It was still listed for sale that week, the store was open (Christmas and closures excluded), and it wasn't a new product.
5. Sales recovered within a week, to at least half the normal rate.

**Lost sales** = normal daily units × days in the gap × that week's price. The rules are strict on purpose, so the estimate is conservative.

**Forecasting and reorder points.** For the priority list, I removed stockout days, since they show zero sales, not zero demand, and forecast daily demand with exponential smoothing (ETS) using a weekly pattern. On 28 days the model never saw, it had 16% less error than "same day last week" (WAPE 45.6% vs 54.4%). Reorder point = expected demand over a 7-day lead time + safety stock for a 95% service level. Both lead time and service level are assumptions, since the data doesn't include them.

![Forecast test](output/charts/05_forecast_test.png)

**Limitations.** Stockouts are inferred from sales, not confirmed with inventory records. The figures cover the products in this dataset only, not whole-store sales.

**Files**

```
R/01_prepare_data.R        builds the daily sales and price tables, finds store closure days
R/02_detect_stockouts.R    applies the stockout rules and estimates lost sales
R/03_sql_analysis.R        loads the results into SQLite and runs the SQL queries
R/04_forecast_reorder.R    demand forecasts, accuracy test, reorder points
R/05_charts.R              charts
sql/stockout_analysis.sql  the SQL queries (by store, state, department, product, holiday)
output/tables/             all results as CSV
Walmart_Restock_Planner.xlsx
```

**To run it:** download the *M5 Forecasting - Accuracy* data from Kaggle into `data/m5/`, install the R packages `data.table`, `forecast`, `ggplot2`, `scales`, `DBI` and `RSQLite`, and run the R scripts in order.

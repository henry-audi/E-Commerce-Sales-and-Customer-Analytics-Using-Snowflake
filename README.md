# Olist | E-Commerce Sales and Customer Analytics

**Snowflake SQL · Tableau · Brazil · Brazilian reais (BRL)**

[Explore the interactive dashboard](https://public.tableau.com/views/OlistE-CommerceSalesandCustomerAnalytics/ExecutiveSalesOverview) · [Download the Tableau workbook](Dashboard/Olist%20Executive%20Sales%20Dashboard.twbx) · [Read the analysis queries](SQL/05_business_analysis.sql)

I analyzed **96,478 delivered orders** to understand what drove monthly sales, where demand was concentrated and how delivery delays related to customer reviews. I used Snowflake to build an order-level dataset and Tableau to present the results.

**November 2017 was the strongest sales month.** Merchandise sales reached R$987,765.37. Compared with October, delivered orders rose from 4,478 to 7,289 while average order value fell from R$144.76 to R$135.51. Higher order volume drove the increase.

[![Olist dashboard showing sales trends, Brazilian states, product categories, monthly growth and payment methods](Dashboard/Olist_Ecommerce%20Dashboard.png)](https://public.tableau.com/views/OlistE-CommerceSalesandCustomerAnalytics/ExecutiveSalesOverview)

## Executive metrics

| Metric | Result | Calculation |
|---|---:|---|
| Merchandise sales | R$13,221,498.11 | Sum of item prices on delivered orders, excluding freight |
| Delivered orders | 96,478 | Orders with delivered status |
| Average order value | R$137.04 | Average merchandise value per delivered order with a recorded item value |
| Unique shoppers | 93,358 | Distinct customer_unique_id values on delivered orders |
| On-time delivery | 93.23% | Share delivered by the estimated calendar date among orders with both dates available |

## Findings and recommendations

| Finding | Recommended action |
|---|---|
| November 2017 order volume rose about 63% from October while average order value fell about 6%. | Use order counts alongside sales forecasts when planning peak staffing. Check promotion dates before attributing the spike to a campaign. |
| São Paulo accounted for R$5.07M, or 38.33% of merchandise sales. | Compare late order counts and rates across São Paulo delivery routes to prioritize carrier reviews. |
| Health & Beauty led all categories with R$1.23M across 8,647 delivered orders. | Review stock availability and margins for the category’s leading products before expanding inventory. |
| Credit cards represented 78.46% of payment value. | Track authorization failures by payment provider to assess the potential impact of card processing outages. |

Payment share uses the value of payments across all methods. An order can use multiple methods, so adding order counts across methods can count an order more than once.

## How I built the dataset

I used nine CSV files from the [Brazilian E-Commerce Public Dataset by Olist](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce) covering orders, items, customers, sellers, products, category translations, payments, reviews and geolocation.

| Snowflake schema | Purpose |
|---|---|
| RAW | Store the source tables and check identifiers, missing values and relationships between tables. |
| STAGING | Standardize dates, prices, ZIP prefixes and category names. Collapse valid reviews into one average score per order. |
| MART | Combine item totals, freight, payments, delivery dates and reviews in FACT_ORDERS, with one row per order. |

### Preventing double counting

An order with three items and two payments would produce six rows if items and payments were joined directly by order ID. I summed each table by order before joining it to the orders table. I then compared the row count with the distinct order count and checked financial totals against the staging views.

### Customer and delivery analysis

The [business analysis script](SQL/05_business_analysis.sql) also examines questions beyond the dashboard.

- **Repeat purchasing** — Group delivered orders by customer_unique_id, then compare shoppers with one order against those with two or more. The difference between order count and shopper count does not measure the number of repeat shoppers.
- **Delivery and reviews** — Compare average scores for on-time orders and orders arriving 1–3, 4–7 or 8+ days late. Review coverage helps show how many orders contributed to the comparison.
- **Seller and category comparisons** — Require at least 100 eligible orders per seller or 100 reviewed orders per category. Delivery outcomes and reviews apply to the whole order, so a multi-seller order cannot establish which seller caused a delay.

## Reproduce the project

To explore the results directly, open the [Tableau workbook](Dashboard/Olist%20Executive%20Sales%20Dashboard.twbx) or browse the [processed CSV exports](processed/). To rebuild the analysis in Snowflake, use the following sequence.

1. Run [01_setup.sql](SQL/01_setup.sql) to create OLIST_WH and the three schemas in OLIST_ANALYTICS. Select OLIST_WH as the active warehouse.
2. Load the nine source CSVs into RAW. The scripts assume this import is complete. Use the table names referenced in [03_build_staging.sql](SQL/03_build_staging.sql). The translation view expects columns C1 and C2.
3. Run the raw table checks in [02_validate_raw.sql](SQL/02_validate_raw.sql). **Save the category translation check for step 4** because it reads a staging view.
4. Run [03_build_staging.sql](SQL/03_build_staging.sql), then run the deferred translation check. Review missing identifiers, unmatched records and invalid amounts before continuing.
5. Run [04_build_mart.sql](SQL/04_build_mart.sql) and confirm that the order row count equals the distinct order count.
6. Run [05_business_analysis.sql](SQL/05_business_analysis.sql). Compare the monthly totals with the executive metrics above. The [Dashboard folder](Dashboard/) contains the workbook and preview image.

### Optional incremental load demo

[06_incremental_load.sql](SQL/06_incremental_load.sql) uses an append-only Snowflake Stream and a triggered Task to load sample orders into a separate staging table. MERGE inserts previously unseen order IDs. This demonstration runs independently of the dashboard refresh.

Run the script in sections. On a fresh run, wait for the first five orders to appear in staging before inserting the second batch. Rerun the validation query and confirm 10 distinct staged orders and zero pending stream rows before suspending the task.

## Coverage and limitations

The dashboard starts its timeline in August 2016. The monthly export contains 23 observed purchase months from September 2016 through August 2018, with no November 2016 row. Missing months are left unreported. The growth chart covers February 2017 through August 2018 and compares each month with the preceding calendar month.

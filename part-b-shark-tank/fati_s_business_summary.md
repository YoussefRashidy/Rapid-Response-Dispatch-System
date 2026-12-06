# Part B: Shark Tank Tech Team: Fati's

**Business Summary, Proposed System Requirements, and 100x Growth Scenario**

---

## 1. Business Summary

**Business and products.** Fati's as an Egyptian specialty dessert company founded by Abdulrahman Ahmed and Fatma Ahmed. It sells handmade donuts in classic American, filled, and Egyptian-inspired varieties. The brief presents scratch baking, custom flavors, and social-media marketing as parts of the brand's approach.

**Customers and sales channels.** Fati's describes online orders for next-day delivery, planned instant delivery in selected areas, advance orders, and sales through The Bakery Shop branches. The database represents direct customer orders and records branch details. It does not yet record what products are delivered to each branch or how many the branch sells.

**Business figures in the brief.** Fati's reports about **5 million Egyptian pounds** in yearly sales, more than **100,000 donuts** sold in 2023, and a **47% net profit margin**. It also describes a **3 million Egyptian pound investment for 20% ownership**, a five-year exclusivity agreement in Egypt for selected varieties, and a possible 5% ownership earn-back over three years if targets are met. These figures come from the business brief. The database does not verify the deal or calculate company-wide profit. Its donut report subtracts the listed cost to make one donut from its listed price; it does not include all business expenses.

**Use of investment.** Fati's says that about **2 million Egyptian pounds** would buy kitchen equipment and increase production. The database records kitchen capacity and the quantities made and left unsold in each production batch. It does not calculate whether the equipment met a financial target.

---

## 2. Proposed System Requirements and Current Scope

The lists below separate the intended system from what the current database can record. The project has files that create the database, add sample records, and run reports. These files describe and query data; they are not a finished customer website or app.

### Customer orders
* **In the database:** customer accounts, saved addresses, donuts for sale, three order types (`NEXT_DAY`, `INSTANT`, and `PRE_ORDER`), items in each order, the price at the time of sale, box styles, optional icing text, order status, and payment method and status.
* **Needed for a working app:** account registration and sign-in, checkout and payment connections, a check that an instant order is going to an eligible area, and screens for customers. The `password_hash` field can store a protected password value, but does not provide sign-in by itself.
* **Not in the database yet:** a way to mark customers who live abroad, steps for international delivery, courier assignment, or a record of each order status change. Only the current order status is stored.

### Kitchen, ingredients, and production
* **In the database:** kitchens and daily capacity, suppliers and delivery times, ingredient prices and stock, the amounts of ingredients used in each donut through `donut_ingredients`, and production batches with amounts made and left unsold.
* **Needed for a working app:** staff screens to record production and stock changes. The database does not automatically subtract ingredients from stock or keep a full history of stock changes.

### The Bakery Shop branches and marketing
* **In the database:** partner branch names, cities, whether each branch is active, exclusivity end dates, marketing campaigns, discount codes, social media platforms, views, and likes.
* **Still needed:** a table to record each branch, donut, date, number delivered, number sold, and sale price. Until the team adds it, the database cannot report branch sales or branch revenue. The database also stores an exclusivity end date, but not the full contract or the list of covered donuts.

### Reports already represented by the query file
* **Price and cost:** compare the listed price of each active donut with its cost to make. This gives the amount left before other expenses, not the company's net profit.
* **Marketing:** compare social media views and likes with orders linked to each campaign. The report adds up posts and orders separately so the same result is not counted more than once. Its percentage compares sales with advertising cost. It does not subtract the cost of making products or other expenses, so it is not a profit measure.
* **Production and ingredients:** compare amounts made and left unsold by kitchen and sales type; estimate ingredient cost by donut and local or imported origin. Ingredient amounts and prices must use the same units.
* **Orders and products:** summarize order and payment status, units and sales by donut and box style, delivery demand by area, and customers who order more than once.
* **Supplies and branches:** list ingredient stock and supplier delivery times, and count active The Bakery Shop branches by city and exclusivity end date. The branch report does not show branch sales.

---

## 3. 100x Growth Scenario

If yearly sales grew by 100x from the brief's figure of about 100,000 donuts, that would mean about **10 million donuts per year**. This is an example for planning, not a prediction. The current database does not use extra database copies, saved results, time-based data sections, or several databases working together. The team should add these only if measurements show that they are needed.

1. **Finish the data model.** Add a table for items delivered to and sold by each partner branch. Decide how to record the price, date, branch, and donut. This is needed before the team can measure branch sales accurately.
2. **Measure the database as it grows.** Track order and production amounts, database size, slow reports, and the time needed to save and restore a backup. Review how the database handles each report, then add lookup indexes for the searches that are actually slow. Keep the current MySQL setup while it meets the team's needs.
3. **Move heavy reports if they slow daily work.** If reports slow checkout or kitchen work, test extra database copies for reports or a separate reporting database. Save common results, such as the active menu, only if measurements show this would help. Decide how saved results will be refreshed when prices or products change.
4. **Plan for old data.** Decide how long to keep old orders and campaign results. Test splitting data into time-based sections only if reports or storage need it. This can affect how tables and links between records are designed.
5. **Use several databases only as a last step.** If one database remains too slow after the earlier changes, consider splitting the data across several databases. Choose how to split it only after checking how the team needs to look up customers, orders, kitchens, and branches together.
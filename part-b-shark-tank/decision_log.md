# Part B: Shark Tank Tech Team: Decision Log (Fati's)

## 1. Database Tables and Sales Types

| **Entry B-01** | **Owner:** Yousef | **Date:** 2026-12-03 |
| :--- | :--- | :--- |
| **Decision** | Keep direct customer orders (`orders`) separate from planned store deliveries and sales. | |
| **Context** | The business brief describes Fati's selling directly online and supplying products to The Bakery Shop branches. These are different kinds of records. | |
| **Options considered** | 1. One `orders` table with a sales-type field (*Pro:* all sales in one table; *Con:* some fields would be empty for one type of sale, and the rules differ).<br>2. Separate `orders` and a planned `partner_store_allocations` table (*Pro:* each table records one kind of activity; *Con:* a combined revenue report must add the two totals). | |
| **Choice and reason** | Option 2. An `orders` row records a customer's purchase. A future store table should record how many items were delivered to and sold by each branch each day. The current database has `orders` and `partner_stores`, but no table for store deliveries or sales. Query 6 reports active branches and exclusivity dates; it cannot report store sales or revenue. | |
| **AI Input** | The AI first suggested one table for both kinds of sales. We chose separate tables because they record different activities. | |

---

| **Entry B-02** | **Owner:** Mostafa | **Date:** 2026-12-03 |
| :--- | :--- | :--- |
| **Decision** | Record whether each ingredient is local or imported in `ingredients.sourcing_type`. | |
| **Context** | The business brief describes a mix of local and imported ingredients and a goal of increasing local sourcing. The schema records sourcing type so ingredient costs can be grouped by origin. | |
| **Options considered** | 1. Work out origin from `suppliers.country` each time (*Pro:* no extra field; *Con:* every ingredient cost report needs another table).<br>2. Store `sourcing_type` directly on `ingredients` (*Pro:* fast filtering/grouping; *Con:* minor redundancy with supplier country). | |
| **Choice and reason** | Option 2. Query 4 can group recipe ingredient costs by local or imported origin without guessing from the supplier's country. This report does not show all company costs or profits. | |
| **AI Input** | The AI suggested storing the origin on `ingredients` and drafted the query that compares local and imported ingredient costs. | |

---

| **Entry B-03** | **Owner:** Anas | **Date:** 2026-12-03 |
| :--- | :--- | :--- |
| **Decision** | Use `donut_ingredients` to list the ingredients and amounts used in each donut recipe. | |
| **Context** | The business brief describes frequent recipe development. The database needs to record which ingredients and quantities belong to each donut so the team can calculate ingredient-cost estimates. | |
| **Options considered** | 1. Store the ingredient list as text on `donuts` (*Pro:* simple to read; *Con:* the database cannot check that each ingredient exists or add up its cost reliably).<br>2. Use a separate `donut_ingredients` table (*Pro:* the database can check ingredients and calculate their cost; *Con:* reports need another table). | |
| **Choice and reason** | Option 2. Each row links one donut to one ingredient. The database checks that both exist and that the recipe amount is above zero. Cost estimates use current ingredient prices. The database does not save old recipe costs or automatically reduce stock. | |
| **AI Input** | The AI suggested a separate recipe table. The current table uses both item identifiers together to keep each pairing unique, and records amounts in the ingredient's own unit. It has no field for ingredient role, such as dough or topping. | |

---

| **Entry B-04** | **Owner:** Nour | **Date:** 2026-12-04 |
| :--- | :--- | :--- |
| **Decision** | Store next-day, instant, and advance orders in `orders.order_type`; mark instant-delivery areas in the address record. | |
| **Context** | The business brief describes next-day delivery, planned instant delivery in selected zones, and advance pre-orders. The current schema has these three order types and an address zone flag, but no diaspora-customer field. | |
| **Options considered** | 1. Separate order tables per fulfillment speed (*Pro:* isolated workflows; *Con:* duplicates payment and line-item tables).<br>2. One `orders` table with a fixed list of values for `order_type`, and `addresses.is_instant_delivery_zone` (*Pro:* one order and payment model; *Con:* the app must check that the address is in an eligible area). | |
| **Choice and reason** | Option 2. All order types use the same order and payment tables. The address field can help the application check whether an address is in an instant-delivery area. More customer information would be needed to compare customer groups. | |
| **AI Input** | The AI suggested adding `is_instant_delivery_zone` to `addresses`. We kept it so the application can check an address before accepting an instant order. | |

---

## 2. Business Rules, Attribution & Precision

| **Entry B-05** | **Owner:** Anas | **Date:** 2026-12-04 |
| :--- | :--- | :--- |
| **Decision** | Record The Bakery Shop branch exclusivity end dates in `partner_stores` and prevent duplicate branch names for the same partner. | |
| **Context** | The business brief describes a five-year exclusivity agreement for selected products in Egypt, while international expansion remains open. | |
| **Options considered** | 1. Keep all branch dates only in legal documents (*Pro:* simpler database; *Con:* branch dates cannot be listed in a database report).<br>2. Store the end date and city in `partner_stores` (*Pro:* branches can be listed by city and date; *Con:* someone must update dates when agreements change). | |
| **Choice and reason** | Option 2. Query 6 lists active branches by city and shows their recorded end dates. A database rule prevents the same partner and branch from being entered twice. The database records the date supplied to it; it does not check the legal agreement. | |
| **AI Input** | The AI suggested a rule that prevents duplicate partner and branch names. We kept it. | |

---

| **Entry B-06** | **Owner:** Esraa | **Date:** 2026-12-04 |
| :--- | :--- | :--- |
| **Decision** | Save the item price and customer choices on `order_items` when an order is placed. | |
| **Context** | Catalog prices can change after a sale. Using today's price to calculate an old order would change the recorded value of that sale. | |
| **Options considered** | 1. Use the current catalog price in every sales report (*Pro:* no repeated price field; *Con:* old sales totals change when the catalog price changes).<br>2. Save `unit_price`, `box_theme`, and optional `custom_icing_text` with each order item (*Pro:* keeps the price and choices from the time of sale; *Con:* some details are stored in more than one place). | |
| **Choice and reason** | Option 2. The database saves the price and choices with each order item. Query 7 uses that saved price to total sales. The item identifier still links the order to the donut in the catalog. | |
| **AI Input** | The AI recommended using the saved order price in old sales reports instead of the current catalog price. Query 7 follows this approach. | |

---

| **Entry B-07** | **Owner:** Esraa | **Date:** 2026-12-05 |
| :--- | :--- | :--- |
| **Decision** | Add up campaign post results and related orders separately before combining them in the campaign report. | |
| **Context** | A campaign may have several posts and several orders. Joining both lists before adding them can count the same post or order more than once. | |
| **Options considered** | 1. Join every post directly to every order for the campaign (*Pro:* short query; *Con:* repeats counts and sales totals).<br>2. Add up post results and orders separately for each campaign, then join the totals (*Pro:* avoids counting the same result more than once; *Con:* takes two steps). | |
| **Choice and reason** | Option 2. Query 2 adds up posts and orders separately, leaving cancelled orders out. It shows zero when there is no activity and leaves the percentage blank when ad spending is zero. The percentage compares sales revenue with advertising cost. It does not subtract product costs or other expenses, so it is not a profit measure. | |
| **AI Input** | The AI recommended adding up each list separately to avoid counting results more than once. The query also handles campaigns with no activity and campaigns with no advertising cost. | |

---

| **Entry B-08** | **Owner:** Mostafa | **Date:** 2026-12-05 |
| :--- | :--- | :--- |
| **Decision** | Use exact decimal number types for prices, ingredient stock, and recipe amounts. | |
| **Context** | Prices need two decimal places. Ingredient stock and recipe amounts can have fractional values. Approximate number types can introduce small rounding differences. | |
| **Options considered** | 1. Approximate number types such as `FLOAT` and `DOUBLE` (*Pro:* compact storage; *Con:* small rounding differences in sums).<br>2. Exact decimal types `DECIMAL(10,2)` and `DECIMAL(12,3)` (*Pro:* store the chosen decimal places exactly; *Con:* use slightly more space). | |
| **Choice and reason** | Option 2. Exact decimal values avoid approximate rounding for prices and support fractional ingredient amounts. These number types do not prove the business's reported 47% net profit margin; the database does not include every company expense. | |
| **AI Input** | The AI reviewed the database definition and suggested three decimal places for ingredient amounts such as parts of a kilogram or liter. We kept that precision. | |
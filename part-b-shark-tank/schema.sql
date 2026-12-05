-- schema.sql

CREATE DATABASE IF NOT EXISTS fatties_db
  CHARACTER SET utf8mb4
  COLLATE utf8mb4_unicode_ci;

USE fatis_db;

SET FOREIGN_KEY_CHECKS = 0;
DROP TABLE IF EXISTS partner_stores;
DROP TABLE IF EXISTS production_batches;
DROP TABLE IF EXISTS payments;
DROP TABLE IF EXISTS payment_methods;
DROP TABLE IF EXISTS order_items;
DROP TABLE IF EXISTS orders;
DROP TABLE IF EXISTS content_pieces;
DROP TABLE IF EXISTS social_campaigns;
DROP TABLE IF EXISTS donut_ingredients;
DROP TABLE IF EXISTS ingredients;
DROP TABLE IF EXISTS suppliers;
DROP TABLE IF EXISTS donuts;
DROP TABLE IF EXISTS kitchens;
DROP TABLE IF EXISTS addresses;
DROP TABLE IF EXISTS users;
SET FOREIGN_KEY_CHECKS = 1;

-- 1. Users (Customers, Kitchen/Production Staff, Admins/Founders)
CREATE TABLE users (
                       user_id              BIGINT AUTO_INCREMENT PRIMARY KEY,
                       full_name            VARCHAR(150) NOT NULL,
                       email                VARCHAR(191) NOT NULL UNIQUE,
                       phone                VARCHAR(30)  NOT NULL UNIQUE,
                       password_hash        VARCHAR(255) NOT NULL,
                       role                 ENUM('CUSTOMER', 'CHEF', 'OPERATIONS', 'ADMIN') NOT NULL DEFAULT 'CUSTOMER',
                       created_at           TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,

                       INDEX idx_users_role (role)
);

-- 2. Delivery Addresses (Next-Day, Instant Delivery Zones, Pre-Orders)
CREATE TABLE addresses (
                           address_id               BIGINT AUTO_INCREMENT PRIMARY KEY,
                           user_id                  BIGINT       NOT NULL,
                           city                     VARCHAR(50)  NOT NULL,
                           district_zone            VARCHAR(100) NOT NULL,
                           street_details           VARCHAR(255) NOT NULL,
                           is_instant_delivery_zone BOOLEAN      NOT NULL DEFAULT FALSE,
                           latitude                 DECIMAL(10, 8) NULL,
                           longitude                DECIMAL(11, 8) NULL,

                           CONSTRAINT fk_addresses_user
                               FOREIGN KEY (user_id) REFERENCES users(user_id)
                                   ON DELETE CASCADE,

                           CONSTRAINT chk_address_coords
                               CHECK (
                                   (latitude  IS NULL OR (latitude  BETWEEN -90.0  AND 90.0)) AND
                                   (longitude IS NULL OR (longitude BETWEEN -180.0 AND 180.0))
                                   ),

                           INDEX idx_addresses_city_zone (city, district_zone),
                           INDEX idx_addresses_instant (is_instant_delivery_zone)
);

-- 3. Kitchens (Scratch Production & CAPEX Automation)
CREATE TABLE kitchens (
                          kitchen_id           BIGINT AUTO_INCREMENT PRIMARY KEY,
                          name                 VARCHAR(100) NOT NULL,
                          city                 VARCHAR(50)  NOT NULL,
                          daily_capacity_units INT          NOT NULL,
                          is_automated         BOOLEAN      NOT NULL DEFAULT FALSE,

                          CONSTRAINT chk_kitchen_capacity
                              CHECK (daily_capacity_units > 0),

                          INDEX idx_kitchen_city (city)
);

-- 4. Donuts Catalog (American Cake, Premium Filled, Egyptian Fusion)
CREATE TABLE donuts (
                        donut_id       BIGINT AUTO_INCREMENT PRIMARY KEY,
                        name           VARCHAR(100) NOT NULL UNIQUE,
                        category       ENUM('AMERICAN_CAKE', 'PREMIUM_FILLED', 'EGYPTIAN_FUSION') NOT NULL,
                        base_price     DECIMAL(10, 2) NOT NULL,
                        unit_cogs      DECIMAL(10, 2) NOT NULL,
                        weight_grams   INT            NOT NULL,
                        is_viral_trend BOOLEAN        NOT NULL DEFAULT FALSE,
                        is_active      BOOLEAN        NOT NULL DEFAULT TRUE,
                        launched_at    DATE           NOT NULL,

                        CONSTRAINT chk_donut_pricing
                            CHECK (base_price >= 0 AND unit_cogs >= 0),

                        CONSTRAINT chk_donut_weight
                            CHECK (weight_grams > 0),

                        INDEX idx_donuts_category_active (category, is_active)
);

-- 5. Suppliers (Local & Imported Ingredient Vendors)
CREATE TABLE suppliers (
                           supplier_id    BIGINT AUTO_INCREMENT PRIMARY KEY,
                           company_name   VARCHAR(150) NOT NULL,
                           country        VARCHAR(60)  NOT NULL,
                           contact_phone  VARCHAR(30)  NOT NULL,
                           lead_time_days INT          NOT NULL DEFAULT 3,

                           CONSTRAINT chk_supplier_lead
                               CHECK (lead_time_days >= 0),

                           INDEX idx_supplier_country (country)
);

-- 6. Ingredients
CREATE TABLE ingredients (
                             ingredient_id   BIGINT AUTO_INCREMENT PRIMARY KEY,
                             supplier_id     BIGINT         NOT NULL,
                             name            VARCHAR(100)   NOT NULL,
                             sourcing_type   ENUM('LOCAL', 'IMPORTED') NOT NULL,
                             unit_of_measure ENUM('GRAM', 'KILOGRAM', 'MILLILITER', 'LITER', 'PIECE') NOT NULL,
                             cost_per_unit   DECIMAL(10, 2) NOT NULL,
                             stock_quantity  DECIMAL(12, 3) NOT NULL DEFAULT 0.000,

                             CONSTRAINT fk_ingredients_supplier
                                 FOREIGN KEY (supplier_id) REFERENCES suppliers(supplier_id)
                                     ON DELETE RESTRICT,

                             CONSTRAINT chk_ingredient_cost
                                 CHECK (cost_per_unit >= 0),

                             CONSTRAINT chk_ingredient_stock
                                 CHECK (stock_quantity >= 0),

                             INDEX idx_ingredients_sourcing (sourcing_type)
);

-- 7. Donut Ingredients (M:N relationship "uses", attribute: quantity)
--    `quantity` is expressed in the ingredient's own unit_of_measure.
CREATE TABLE donut_ingredients (
                                   donut_id      BIGINT         NOT NULL,
                                   ingredient_id BIGINT         NOT NULL,
                                   quantity      DECIMAL(10, 3) NOT NULL,

                                   PRIMARY KEY (donut_id, ingredient_id),

                                   CONSTRAINT fk_donut_ingredients_donut
                                       FOREIGN KEY (donut_id) REFERENCES donuts(donut_id)
                                           ON DELETE CASCADE,

                                   CONSTRAINT fk_donut_ingredients_ingredient
                                       FOREIGN KEY (ingredient_id) REFERENCES ingredients(ingredient_id)
                                           ON DELETE RESTRICT,

                                   CONSTRAINT chk_donut_ingredient_qty
                                       CHECK (quantity > 0),

                                   INDEX idx_donut_ingredients_ingredient (ingredient_id)
);

-- 8. Social Campaigns (Organic Viral Content & Paid Pushes)
CREATE TABLE social_campaigns (
                                  campaign_id   BIGINT AUTO_INCREMENT PRIMARY KEY,
                                  title         VARCHAR(150)   NOT NULL,
                                  promo_code    VARCHAR(30)    NOT NULL UNIQUE,
                                  ad_spend_egp  DECIMAL(12, 2) NOT NULL DEFAULT 0.00,
                                  start_date    DATE           NOT NULL,
                                  end_date      DATE           NULL,

                                  CONSTRAINT chk_campaign_spend
                                      CHECK (ad_spend_egp >= 0),

                                  CONSTRAINT chk_campaign_dates
                                      CHECK (end_date IS NULL OR end_date >= start_date),

                                  INDEX idx_campaign_promo (promo_code)
) ENGINE=InnoDB;

-- 9. Content Pieces (TikTok, Instagram, etc.)
CREATE TABLE content_pieces (
                                content_id        BIGINT AUTO_INCREMENT PRIMARY KEY,
                                campaign_id       BIGINT NOT NULL,
                                featured_donut_id BIGINT NOT NULL,
                                platform          ENUM('TIKTOK', 'INSTAGRAM', 'FACEBOOK', 'YOUTUBE') NOT NULL,
                                views_count       BIGINT NOT NULL DEFAULT 0,
                                likes_count       BIGINT NOT NULL DEFAULT 0,
                                published_at      TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,

                                CONSTRAINT fk_content_campaign
                                    FOREIGN KEY (campaign_id) REFERENCES social_campaigns(campaign_id)
                                        ON DELETE CASCADE,

                                CONSTRAINT fk_content_donut
                                    FOREIGN KEY (featured_donut_id) REFERENCES donuts(donut_id)
                                        ON DELETE RESTRICT,

                                CONSTRAINT chk_content_counts
                                    CHECK (views_count >= 0 AND likes_count >= 0),

                                INDEX idx_content_metrics (views_count, likes_count)
);

-- 10. Direct-to-Consumer Orders (NEXT_DAY, INSTANT, PRE_ORDER)
CREATE TABLE orders (
                        order_id               BIGINT AUTO_INCREMENT PRIMARY KEY,
                        user_id                BIGINT         NOT NULL,
                        address_id             BIGINT         NOT NULL,
                        kitchen_id             BIGINT         NOT NULL,
                        campaign_id            BIGINT         NULL,
                        order_type             ENUM('NEXT_DAY', 'INSTANT', 'PRE_ORDER') NOT NULL,
                        status                 ENUM('PENDING', 'BAKING', 'OUT', 'DELIVERED', 'CANCELLED')
       NOT NULL DEFAULT 'PENDING',
                        scheduled_delivery_date DATE          NOT NULL,
                        total_amount           DECIMAL(10, 2) NOT NULL,
                        delivery_fee           DECIMAL(8, 2)  NOT NULL DEFAULT 0.00,
                        created_at             TIMESTAMP      NOT NULL DEFAULT CURRENT_TIMESTAMP,

                        CONSTRAINT fk_orders_user
                            FOREIGN KEY (user_id) REFERENCES users(user_id)
                                ON DELETE RESTRICT,

                        CONSTRAINT fk_orders_address
                            FOREIGN KEY (address_id) REFERENCES addresses(address_id)
                                ON DELETE RESTRICT,

                        CONSTRAINT fk_orders_kitchen
                            FOREIGN KEY (kitchen_id) REFERENCES kitchens(kitchen_id)
                                ON DELETE RESTRICT,

                        CONSTRAINT fk_orders_campaign
                            FOREIGN KEY (campaign_id) REFERENCES social_campaigns(campaign_id)
                                ON DELETE SET NULL,

                        CONSTRAINT chk_order_amounts
                            CHECK (total_amount >= 0 AND delivery_fee >= 0),

                        INDEX idx_orders_status_date (status, scheduled_delivery_date),
                        INDEX idx_orders_type_created (order_type, created_at)
);

-- 11. Order Items (Line Items, Custom Icing & Box Themes)
CREATE TABLE order_items (
                             order_item_id     BIGINT AUTO_INCREMENT PRIMARY KEY,
                             order_id          BIGINT         NOT NULL,
                             donut_id          BIGINT         NOT NULL,
                             quantity          INT            NOT NULL,
                             unit_price        DECIMAL(10, 2) NOT NULL,
                             custom_icing_text VARCHAR(60)    NULL,
                             box_theme         VARCHAR(50)    NOT NULL DEFAULT 'CLASSIC_PINK',

                             CONSTRAINT fk_items_order
                                 FOREIGN KEY (order_id) REFERENCES orders(order_id)
                                     ON DELETE CASCADE,

                             CONSTRAINT fk_items_donut
                                 FOREIGN KEY (donut_id) REFERENCES donuts(donut_id)
                                     ON DELETE RESTRICT,

                             CONSTRAINT chk_item_quantity
                                 CHECK (quantity > 0),

                             CONSTRAINT chk_item_unit_price
                                 CHECK (unit_price >= 0),

                             INDEX idx_items_order_donut (order_id, donut_id)
);

-- 12. Payment Methods (lookup: Cash on Delivery, Credit Card, InstaPay, Fawry)
CREATE TABLE payment_methods (
                                 method_id  BIGINT AUTO_INCREMENT PRIMARY KEY,
                                 name       VARCHAR(50) NOT NULL UNIQUE,
                                 is_online  BOOLEAN     NOT NULL DEFAULT TRUE
);

-- 13. Payments (1:1 with Orders, each payment uses one payment method)
CREATE TABLE payments (
                          payment_id     BIGINT AUTO_INCREMENT PRIMARY KEY,
                          order_id       BIGINT         NOT NULL UNIQUE,
                          method_id      BIGINT         NOT NULL,
                          amount_paid    DECIMAL(10, 2) NOT NULL,
                          payment_status ENUM('INITIALIZED', 'SUCCESSFUL', 'FAILED', 'REFUNDED') NOT NULL DEFAULT 'INITIALIZED',
                          paid_at        TIMESTAMP      NULL,

                          CONSTRAINT fk_payments_order
                              FOREIGN KEY (order_id) REFERENCES orders(order_id)
                                  ON DELETE CASCADE,

                          CONSTRAINT fk_payments_method
                              FOREIGN KEY (method_id) REFERENCES payment_methods(method_id)
                                  ON DELETE RESTRICT,

                          CONSTRAINT chk_payment_amount
                              CHECK (amount_paid >= 0),

                          INDEX idx_payments_status (payment_status),
                          INDEX idx_payments_method (method_id)
);

-- 14. Production Batches (Kitchen Runs & Unsold Waste)
CREATE TABLE production_batches (
                                    batch_id          BIGINT AUTO_INCREMENT PRIMARY KEY,
                                    kitchen_id        BIGINT    NOT NULL,
                                    donut_id          BIGINT    NOT NULL,
                                    baked_at          TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,
                                    quantity_produced INT       NOT NULL,
                                    quantity_unsold   INT       NOT NULL DEFAULT 0,
                                    channel           ENUM('ONLINE_B2C', 'WHOLESALE_B2B') NOT NULL,

                                    CONSTRAINT fk_batches_kitchen
                                        FOREIGN KEY (kitchen_id) REFERENCES kitchens(kitchen_id)
                                            ON DELETE RESTRICT,

                                    CONSTRAINT fk_batches_donut
                                        FOREIGN KEY (donut_id) REFERENCES donuts(donut_id)
                                            ON DELETE RESTRICT,

                                    CONSTRAINT chk_batch_quantities
                                        CHECK (quantity_produced > 0 AND quantity_unsold >= 0 AND quantity_unsold <= quantity_produced),

                                    INDEX idx_batches_kitchen_date (kitchen_id, baked_at)
);

-- 15. Partner Stores (TBS Retail Branches & Exclusivity Tracking)
CREATE TABLE partner_stores (
                                store_id             BIGINT AUTO_INCREMENT PRIMARY KEY,
                                partner_brand        VARCHAR(50)  NOT NULL DEFAULT 'The Bakery Shop (TBS)',
                                branch_name          VARCHAR(100) NOT NULL,
                                city                 VARCHAR(50)  NOT NULL,
                                exclusivity_end_date DATE         NOT NULL,
                                is_active            BOOLEAN      NOT NULL DEFAULT TRUE,

                                UNIQUE KEY uq_brand_branch (partner_brand, branch_name),
                                INDEX idx_stores_city_active (city, is_active)
);
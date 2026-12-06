-- seed.sql
-- =====================================================================
-- Fatties (Shark Tank Egypt - Part B) - Seed data
-- Run AFTER schema.sql
-- =====================================================================

USE fatties_db;

-- 1. Users ------------------------------------------------------------
-- NOTE: password_hash values are placeholders, not real bcrypt hashes.
INSERT INTO users (user_id, full_name, email, phone, password_hash, role, created_at) VALUES
                                                                                          (1, 'Nour Hassan',   'nour@fatties.eg',          '+201000000001', '$2a$10$placeholderplaceholderplaceholderplaceholderplaceholde', 'ADMIN',      '2026-01-05 09:00:00'),
                                                                                          (2, 'Omar Khaled',   'omar.ops@fatties.eg',      '+201000000002', '$2a$10$placeholderplaceholderplaceholderplaceholderplaceholde', 'OPERATIONS', '2026-01-06 09:00:00'),
                                                                                          (3, 'Mariam Adel',   'mariam.chef@fatties.eg',   '+201000000003', '$2a$10$placeholderplaceholderplaceholderplaceholderplaceholde', 'CHEF',       '2026-01-07 09:00:00'),
                                                                                          (4, 'Youssef Samir', 'youssef.chef@fatties.eg',  '+201000000004', '$2a$10$placeholderplaceholderplaceholderplaceholderplaceholde', 'CHEF',       '2026-01-07 09:30:00'),
                                                                                          (5, 'Salma Mostafa', 'salma.m@example.com',      '+201100000005', '$2a$10$placeholderplaceholderplaceholderplaceholderplaceholde', 'CUSTOMER',   '2026-09-20 14:12:00'),
                                                                                          (6, 'Ahmed Fathy',   'ahmed.f@example.com',      '+201100000006', '$2a$10$placeholderplaceholderplaceholderplaceholderplaceholde', 'CUSTOMER',   '2026-10-18 19:40:00'),
                                                                                          (7, 'Laila Ibrahim', 'laila.i@example.com',      '+201100000007', '$2a$10$placeholderplaceholderplaceholderplaceholderplaceholde', 'CUSTOMER',   '2026-11-02 11:05:00'),
                                                                                          (8, 'Karim Nabil',   'karim.n@example.com',      '+201100000008', '$2a$10$placeholderplaceholderplaceholderplaceholderplaceholde', 'CUSTOMER',   '2026-11-25 16:50:00');

-- 2. Addresses --------------------------------------------------------
INSERT INTO addresses (address_id, user_id, city, district_zone, street_details, is_instant_delivery_zone, latitude, longitude) VALUES
                                                                                                                                    (1, 5, 'Cairo', 'Zamalek',       '12 Brazil St, Apt 4',            TRUE,  30.06263000, 31.21970000),
                                                                                                                                    (2, 6, 'Cairo', 'Maadi',         '9 Road 233, Degla',              TRUE,  29.96020000, 31.25690000),
                                                                                                                                    (3, 7, 'Cairo', 'Nasr City',     '45 Abbas El Akkad St, Floor 3',  FALSE, 30.05110000, 31.36560000),
                                                                                                                                    (4, 8, 'Giza',  'Sheikh Zayed',  'Compound Beverly Hills, Villa 21', FALSE, 30.04440000, 30.98760000),
                                                                                                                                    (5, 5, 'Cairo', 'New Cairo',     '90th Street, Building 7',        FALSE, 30.01310000, 31.47000000);

-- 3. Kitchens ---------------------------------------------------------
INSERT INTO kitchens (kitchen_id, name, city, daily_capacity_units, is_automated) VALUES
                                                                                      (1, 'Cairo Central Kitchen',   'Cairo', 6000, TRUE),
                                                                                      (2, 'Giza Satellite Kitchen',  'Giza',  2500, FALSE);

-- 4. Donuts -----------------------------------------------------------
INSERT INTO donuts (donut_id, name, category, base_price, unit_cogs, weight_grams, is_viral_trend, is_active, launched_at) VALUES
                                                                                                                               (1, 'Classic Glazed',        'AMERICAN_CAKE',   25.00,  9.00,  60, FALSE, TRUE, '2026-01-15'),
                                                                                                                               (2, 'Chocolate Sprinkle',    'AMERICAN_CAKE',   30.00, 11.00,  65, FALSE, TRUE, '2026-01-15'),
                                                                                                                               (3, 'Pistachio Cream',       'PREMIUM_FILLED',  55.00, 21.00,  95, FALSE, TRUE, '2026-03-01'),
                                                                                                                               (4, 'Lotus Biscoff Filled',  'PREMIUM_FILLED',  60.00, 24.00, 100, TRUE,  TRUE, '2026-10-10'),
                                                                                                                               (5, 'Nutella Hazelnut',      'PREMIUM_FILLED',  58.00, 23.00, 100, FALSE, TRUE, '2026-03-01'),
                                                                                                                               (6, 'Basbousa Donut',        'EGYPTIAN_FUSION', 45.00, 16.00,  85, TRUE,  TRUE, '2026-02-10'),
                                                                                                                               (7, 'Om Ali Donut',          'EGYPTIAN_FUSION', 50.00, 18.00,  90, TRUE,  TRUE, '2026-02-10'),
                                                                                                                               (8, 'Kunafa Crunch',         'EGYPTIAN_FUSION', 52.00, 19.00,  90, FALSE, TRUE, '2026-06-20');

-- 5. Suppliers --------------------------------------------------------
INSERT INTO suppliers (supplier_id, company_name, country, contact_phone, lead_time_days) VALUES
                                                                                              (1, 'Delta Flour Mills',        'Egypt',   '+20225550101', 2),
                                                                                              (2, 'Nile Dairy Co.',           'Egypt',   '+20225550102', 1),
                                                                                              (3, 'Cairo Nuts & Sweets Trading', 'Egypt', '+20225550103', 3),
                                                                                              (4, 'Belgian Cocoa House',      'Belgium', '+3225550104',  14),
                                                                                              (5, 'Lotus Bakeries Export',    'Belgium', '+3225550105',  14);

-- 6. Ingredients ------------------------------------------------------
-- cost_per_unit is per unit_of_measure; stock_quantity is in that same unit.
INSERT INTO ingredients (ingredient_id, supplier_id, name, sourcing_type, unit_of_measure, cost_per_unit, stock_quantity) VALUES
                                                                                                                              (1,  1, 'Bread Flour',             'LOCAL',    'KILOGRAM',  18.00,  500.000),
                                                                                                                              (2,  1, 'Semolina',                'LOCAL',    'KILOGRAM',  20.00,  150.000),
                                                                                                                              (3,  1, 'Granulated Sugar',        'LOCAL',    'KILOGRAM',  28.00,  300.000),
                                                                                                                              (4,  2, 'Fresh Milk',              'LOCAL',    'LITER',     22.00,  200.000),
                                                                                                                              (5,  2, 'Butter',                  'LOCAL',    'KILOGRAM', 260.00,   80.000),
                                                                                                                              (6,  2, 'Heavy Cream',             'LOCAL',    'LITER',    120.00,   50.000),
                                                                                                                              (7,  2, 'Eggs',                    'LOCAL',    'PIECE',      3.50, 3000.000),
                                                                                                                              (8,  3, 'Pistachio Paste',         'LOCAL',    'KILOGRAM', 650.00,   25.000),
                                                                                                                              (9,  3, 'Kunafa Vermicelli',       'LOCAL',    'KILOGRAM',  75.00,   40.000),
                                                                                                                              (10, 4, 'Belgian Dark Chocolate',  'IMPORTED', 'KILOGRAM', 420.00,   60.000),
                                                                                                                              (11, 4, 'Hazelnut Chocolate Spread','IMPORTED','KILOGRAM', 280.00,   35.000),
                                                                                                                              (12, 4, 'Rainbow Sprinkles',       'IMPORTED', 'KILOGRAM', 150.00,   20.000),
                                                                                                                              (13, 5, 'Lotus Biscoff Spread',    'IMPORTED', 'KILOGRAM', 310.00,   40.000);

-- 7. Donut Ingredients (relationship "uses", attribute: quantity) -------
-- quantity is per single donut, in the ingredient's unit_of_measure.
INSERT INTO donut_ingredients (donut_id, ingredient_id, quantity) VALUES
-- 1 Classic Glazed
(1, 1, 0.030), (1, 3, 0.012), (1, 4, 0.015), (1, 5, 0.005), (1, 7, 0.250),
-- 2 Chocolate Sprinkle
(2, 1, 0.030), (2, 3, 0.012), (2, 10, 0.015), (2, 12, 0.005),
-- 3 Pistachio Cream
(3, 1, 0.035), (3, 3, 0.010), (3, 8, 0.025), (3, 6, 0.020),
-- 4 Lotus Biscoff Filled
(4, 1, 0.035), (4, 3, 0.010), (4, 13, 0.030),
-- 5 Nutella Hazelnut
(5, 1, 0.035), (5, 3, 0.010), (5, 11, 0.030),
-- 6 Basbousa Donut
(6, 1, 0.030), (6, 2, 0.020), (6, 3, 0.015), (6, 5, 0.008),
-- 7 Om Ali Donut
(7, 1, 0.030), (7, 6, 0.030), (7, 4, 0.020), (7, 3, 0.010),
-- 8 Kunafa Crunch
(8, 1, 0.030), (8, 9, 0.020), (8, 5, 0.010), (8, 3, 0.012);

-- 8. Social Campaigns -------------------------------------------------
INSERT INTO social_campaigns (campaign_id, title, promo_code, ad_spend_egp, start_date, end_date) VALUES
                                                                                                      (1, 'Ramadan Viral Box', 'RAMADAN26', 45000.00, '2026-02-10', '2026-03-20'),
                                                                                                      (2, 'Biscoff Drop',      'BISCOFF10', 20000.00, '2026-10-15', '2026-11-30'),
                                                                                                      (3, 'Back to Uni',       'UNI15',     12000.00, '2026-09-15', NULL);

-- 9. Content Pieces ---------------------------------------------------
INSERT INTO content_pieces (content_id, campaign_id, featured_donut_id, platform, views_count, likes_count, published_at) VALUES
                                                                                                                              (1, 1, 6, 'TIKTOK',    1850000, 214000, '2026-02-12 18:00:00'),
                                                                                                                              (2, 1, 7, 'INSTAGRAM',  420000,  38000, '2026-02-15 20:30:00'),
                                                                                                                              (3, 2, 4, 'TIKTOK',    2400000, 305000, '2026-10-16 17:00:00'),
                                                                                                                              (4, 2, 4, 'YOUTUBE',     95000,   7200, '2026-10-20 15:00:00'),
                                                                                                                              (5, 3, 1, 'INSTAGRAM',  130000,  11000, '2026-09-18 12:00:00'),
                                                                                                                              (6, 3, 5, 'FACEBOOK',    60000,   4100, '2026-09-25 13:30:00');

-- 10. Orders ----------------------------------------------------------
-- total_amount = sum(order_items.quantity * unit_price) + delivery_fee
INSERT INTO orders (order_id, user_id, address_id, kitchen_id, campaign_id, order_type, status, scheduled_delivery_date, total_amount, delivery_fee, created_at) VALUES
                                                                                                                                                                     (1, 5, 1, 1, 2,    'INSTANT',   'DELIVERED', '2026-11-20', 480.00, 30.00, '2026-11-20 12:10:00'),
                                                                                                                                                                     (2, 6, 2, 1, NULL, 'INSTANT',   'DELIVERED', '2026-11-22', 300.00, 30.00, '2026-11-22 16:25:00'),
                                                                                                                                                                     (3, 7, 3, 1, NULL, 'NEXT_DAY',  'DELIVERED', '2026-11-28', 520.00, 40.00, '2026-11-27 10:45:00'),
                                                                                                                                                                     (4, 8, 4, 2, 3,    'NEXT_DAY',  'OUT',       '2026-12-06', 549.00, 45.00, '2026-12-05 18:20:00'),
                                                                                                                                                                     (5, 5, 5, 1, NULL, 'PRE_ORDER', 'PENDING',   '2026-12-20', 640.00, 40.00, '2026-12-04 21:00:00'),
                                                                                                                                                                     (6, 6, 2, 1, NULL, 'INSTANT',   'CANCELLED', '2026-12-01', 120.00, 30.00, '2026-12-01 13:15:00'),
                                                                                                                                                                     (7, 7, 3, 1, NULL, 'NEXT_DAY',  'BAKING',    '2026-12-07', 310.00, 40.00, '2026-12-06 09:30:00');

-- 11. Order Items -----------------------------------------------------
INSERT INTO order_items (order_item_id, order_id, donut_id, quantity, unit_price, custom_icing_text, box_theme) VALUES
                                                                                                                    (1,  1, 4,  6, 60.00, NULL,                  'LOTUS_EDITION'),
                                                                                                                    (2,  1, 6,  2, 45.00, NULL,                  'LOTUS_EDITION'),
                                                                                                                    (3,  2, 3,  4, 55.00, NULL,                  'CLASSIC_PINK'),
                                                                                                                    (4,  2, 1,  2, 25.00, NULL,                  'CLASSIC_PINK'),
                                                                                                                    (5,  3, 1, 12, 25.00, 'Mabrouk',             'CLASSIC_PINK'),
                                                                                                                    (6,  3, 2,  6, 30.00, NULL,                  'CLASSIC_PINK'),
                                                                                                                    (7,  4, 5,  6, 58.00, NULL,                  'CLASSIC_PINK'),
                                                                                                                    (8,  4, 8,  3, 52.00, NULL,                  'CLASSIC_PINK'),
                                                                                                                    (9,  5, 7, 12, 50.00, 'Happy Birthday Sara', 'BIRTHDAY_CONFETTI'),
                                                                                                                    (10, 6, 2,  3, 30.00, NULL,                  'CLASSIC_PINK'),
                                                                                                                    (11, 7, 6,  6, 45.00, NULL,                  'CLASSIC_PINK');

-- 12. Payment Methods -------------------------------------------------
INSERT INTO payment_methods (method_id, name, is_online) VALUES
                                                             (1, 'Cash on Delivery', FALSE),
                                                             (2, 'Credit Card',      TRUE),
                                                             (3, 'InstaPay',         TRUE),
                                                             (4, 'Fawry',            TRUE);

-- 13. Payments (one per order) ----------------------------------------
INSERT INTO payments (payment_id, order_id, method_id, amount_paid, payment_status, paid_at) VALUES
                                                                                                 (1, 1, 3, 480.00, 'SUCCESSFUL',  '2026-11-20 12:12:00'),
                                                                                                 (2, 2, 2, 300.00, 'SUCCESSFUL',  '2026-11-22 16:26:00'),
                                                                                                 (3, 3, 1, 520.00, 'SUCCESSFUL',  '2026-11-28 14:05:00'),
                                                                                                 (4, 4, 4, 549.00, 'SUCCESSFUL',  '2026-12-05 18:40:00'),
                                                                                                 (5, 5, 2,   0.00, 'INITIALIZED', NULL),
                                                                                                 (6, 6, 2, 120.00, 'REFUNDED',    '2026-12-01 13:17:00'),
                                                                                                 (7, 7, 1,   0.00, 'INITIALIZED', NULL);

-- 14. Production Batches ----------------------------------------------
INSERT INTO production_batches (batch_id, kitchen_id, donut_id, baked_at, quantity_produced, quantity_unsold, channel) VALUES
                                                                                                                           (1, 1, 1, '2026-12-04 04:30:00', 800, 35, 'ONLINE_B2C'),
                                                                                                                           (2, 1, 2, '2026-12-04 04:45:00', 600, 28, 'ONLINE_B2C'),
                                                                                                                           (3, 1, 4, '2026-12-04 05:15:00', 900, 12, 'ONLINE_B2C'),
                                                                                                                           (4, 1, 6, '2026-12-04 05:45:00', 700, 40, 'ONLINE_B2C'),
                                                                                                                           (5, 1, 3, '2026-12-04 06:15:00', 500, 20, 'WHOLESALE_B2B'),
                                                                                                                           (6, 1, 5, '2026-12-04 06:30:00', 500, 55, 'WHOLESALE_B2B'),
                                                                                                                           (7, 2, 5, '2026-12-05 05:00:00', 400, 18, 'ONLINE_B2C'),
                                                                                                                           (8, 2, 8, '2026-12-05 05:30:00', 300, 25, 'ONLINE_B2C');

-- 15. Partner Stores --------------------------------------------------
INSERT INTO partner_stores (store_id, branch_name, city, exclusivity_end_date, is_active) VALUES
                                                                                              (1, 'TBS Zamalek',      'Cairo', '2027-06-30', TRUE),
                                                                                              (2, 'TBS Maadi',        'Cairo', '2027-06-30', TRUE),
                                                                                              (3, 'TBS Heliopolis',   'Cairo', '2027-03-31', TRUE),
                                                                                              (4, 'TBS Sheikh Zayed', 'Giza',  '2026-11-30', FALSE);
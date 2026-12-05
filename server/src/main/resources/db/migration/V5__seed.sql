-- V5__seed.sql
-- Local dev/test password for all seeded accounts below: password123
SET @dev_hash = '$2b$10$N9qo8uLOickgx2ZMRZoMyeIjZAgcfl7p92ldGxad68LJZdL17lhWy';
-- 1. Severity Weights (1 - 5)
INSERT INTO severity_weights (severity, weight) VALUES
    (1, 10.00),
    (2, 20.00),
    (3, 40.00),
    (4, 80.00),
    (5, 160.00)
ON DUPLICATE KEY UPDATE weight = VALUES(weight);

-- 2. System Config (baseline operational & aging parameters)
INSERT INTO system_config (config_key, config_value, description) VALUES
      ('aging_rate_per_min', '1.5', 'Effective priority points added per minute an incident waits'),
      ('max_location_age_sec', '15', 'Maximum age in seconds for an operator location to be considered fresh'),
      ('record_location_history', 'false', 'Toggle whether location updates are archived outside current_locations'),
      ('candidate_initial_radius_m', '1000', 'First search radius in metres for find_candidate_operators; doubles until enough operators are found'),
      ('candidate_max_radius_m', '50000', 'Largest search radius in metres for find_candidate_operators')
    ON DUPLICATE KEY UPDATE
                     config_value = VALUES(config_value),
                     description  = VALUES(description);

-- 3. Admin User (seeded only; never created via public signup)
INSERT INTO users (role, full_name, email, password_hash, phone) VALUES
    ('admin', 'System Admin', 'admin@dispatch.local', @dev_hash, NULL)
ON DUPLICATE KEY UPDATE full_name = VALUES(full_name);

-- 4. Citizen Users (citizen1 .. citizen10)
INSERT INTO users (role, full_name, email, password_hash, phone) VALUES
     ('citizen', 'Mona Hassan',     'citizen1@example.com',  @dev_hash, '01010000001'),
     ('citizen', 'Omar Khaled',     'citizen2@example.com',  @dev_hash, '01010000002'),
     ('citizen', 'Salma Adel',      'citizen3@example.com',  @dev_hash, '01010000003'),
     ('citizen', 'Karim Mostafa',   'citizen4@example.com',  @dev_hash, '01010000004'),
     ('citizen', 'Nada Samir',      'citizen5@example.com',  @dev_hash, '01010000005'),
     ('citizen', 'Hassan Ibrahim',  'citizen6@example.com',  @dev_hash, '01010000006'),
     ('citizen', 'Rana Tarek',      'citizen7@example.com',  @dev_hash, '01010000007'),
     ('citizen', 'Youssef Nabil',   'citizen8@example.com',  @dev_hash, '01010000008'),
     ('citizen', 'Laila Fathy',     'citizen9@example.com',  @dev_hash, '01010000009'),
     ('citizen', 'Ahmed Salah',     'citizen10@example.com', @dev_hash, '01010000010')
ON DUPLICATE KEY UPDATE
                     full_name = VALUES(full_name),
                     phone     = VALUES(phone);

-- 5. Operator Users (operator1 .. operator12)
INSERT INTO users (role, full_name, email, password_hash, phone) VALUES
     ('operator', 'Unit Alpha-1 Lead', 'operator1@dispatch.local',  @dev_hash, '01020000001'),
     ('operator', 'Unit Alpha-2 Lead', 'operator2@dispatch.local',  @dev_hash, '01020000002'),
     ('operator', 'Unit Alpha-3 Lead', 'operator3@dispatch.local',  @dev_hash, '01020000003'),
     ('operator', 'Unit Alpha-4 Lead', 'operator4@dispatch.local',  @dev_hash, '01020000004'),
     ('operator', 'Unit Bravo-1 Lead', 'operator5@dispatch.local',  @dev_hash, '01020000005'),
     ('operator', 'Unit Bravo-2 Lead', 'operator6@dispatch.local',  @dev_hash, '01020000006'),
     ('operator', 'Unit Bravo-3 Lead', 'operator7@dispatch.local',  @dev_hash, '01020000007'),
     ('operator', 'Unit Bravo-4 Lead', 'operator8@dispatch.local',  @dev_hash, '01020000008'),
     ('operator', 'Unit Charlie-1',    'operator9@dispatch.local',  @dev_hash, '01020000009'),
     ('operator', 'Unit Charlie-2',    'operator10@dispatch.local', @dev_hash, '01020000010'),
     ('operator', 'Unit Delta-1',      'operator11@dispatch.local', @dev_hash, '01020000011'),
     ('operator', 'Unit Delta-2',      'operator12@dispatch.local', @dev_hash, '01020000012')
ON DUPLICATE KEY UPDATE
                     full_name = VALUES(full_name),
                     phone     = VALUES(phone);

-- Lookup User IDs
SET @c1  = (SELECT id FROM users WHERE email = 'citizen1@example.com');
SET @c2  = (SELECT id FROM users WHERE email = 'citizen2@example.com');
SET @c3  = (SELECT id FROM users WHERE email = 'citizen3@example.com');
SET @c4  = (SELECT id FROM users WHERE email = 'citizen4@example.com');
SET @c5  = (SELECT id FROM users WHERE email = 'citizen5@example.com');
SET @c6  = (SELECT id FROM users WHERE email = 'citizen6@example.com');
SET @c7  = (SELECT id FROM users WHERE email = 'citizen7@example.com');
SET @c8  = (SELECT id FROM users WHERE email = 'citizen8@example.com');
SET @c9  = (SELECT id FROM users WHERE email = 'citizen9@example.com');
SET @c10 = (SELECT id FROM users WHERE email = 'citizen10@example.com');

SET @op1  = (SELECT id FROM users WHERE email = 'operator1@dispatch.local');
SET @op2  = (SELECT id FROM users WHERE email = 'operator2@dispatch.local');
SET @op3  = (SELECT id FROM users WHERE email = 'operator3@dispatch.local');
SET @op4  = (SELECT id FROM users WHERE email = 'operator4@dispatch.local');
SET @op5  = (SELECT id FROM users WHERE email = 'operator5@dispatch.local');
SET @op6  = (SELECT id FROM users WHERE email = 'operator6@dispatch.local');
SET @op7  = (SELECT id FROM users WHERE email = 'operator7@dispatch.local');
SET @op8  = (SELECT id FROM users WHERE email = 'operator8@dispatch.local');
SET @op9  = (SELECT id FROM users WHERE email = 'operator9@dispatch.local');
SET @op10 = (SELECT id FROM users WHERE email = 'operator10@dispatch.local');
SET @op11 = (SELECT id FROM users WHERE email = 'operator11@dispatch.local');
SET @op12 = (SELECT id FROM users WHERE email = 'operator12@dispatch.local');

-- 6. Operators (1-to-1 with operator users)
-- Note: op1 is 'busy' with an 'assigned' incident; op2 is 'busy' with an 'arrived' incident;
-- op3..op8 are 'available'; op9..op12 are 'off_duty'.
INSERT INTO operators (user_id, status, callsign, last_seen_at) VALUES
        (@op1,  'busy',      'RR-01', NOW(3) - INTERVAL 2 SECOND),
        (@op2,  'busy',      'RR-02', NOW(3) - INTERVAL 1 SECOND),
        (@op3,  'available', 'RR-03', NOW(3) - INTERVAL 2 SECOND),
        (@op4,  'available', 'RR-04', NOW(3) - INTERVAL 3 SECOND),
        (@op5,  'available', 'RR-05', NOW(3) - INTERVAL 1 SECOND),
        (@op6,  'available', 'RR-06', NOW(3) - INTERVAL 4 SECOND),
        (@op7,  'available', 'RR-07', NOW(3) - INTERVAL 2 SECOND),
        (@op8,  'available', 'RR-08', NOW(3) - INTERVAL 3 SECOND),
        (@op9,  'off_duty',  'RR-09', NOW(3) - INTERVAL 25 MINUTE),
        (@op10, 'off_duty',  'RR-10', NOW(3) - INTERVAL 40 MINUTE),
        (@op11, 'off_duty',  'RR-11', NOW(3) - INTERVAL 15 MINUTE),
        (@op12, 'off_duty',  'RR-12', NOW(3) - INTERVAL 50 MINUTE)
ON DUPLICATE KEY UPDATE
                     status       = VALUES(status),
                     callsign     = VALUES(callsign),
                     last_seen_at = VALUES(last_seen_at);

-- 7. Current Locations (1-to-1 with operators inside the Alexandria test zone)
INSERT INTO current_locations (operator_id, latitude, longitude, recorded_at) VALUES
      (@op1,  31.201500, 29.918000, NOW(3) - INTERVAL 2 SECOND),
      (@op2,  31.204100, 29.921200, NOW(3) - INTERVAL 1 SECOND),
      (@op3,  31.198200, 29.914500, NOW(3) - INTERVAL 2 SECOND),
      (@op4,  31.206000, 29.924000, NOW(3) - INTERVAL 3 SECOND),
      (@op5,  31.195500, 29.919800, NOW(3) - INTERVAL 1 SECOND),
      (@op6,  31.202800, 29.911500, NOW(3) - INTERVAL 4 SECOND),
      (@op7,  31.197100, 29.925900, NOW(3) - INTERVAL 2 SECOND),
      (@op8,  31.207400, 29.915200, NOW(3) - INTERVAL 3 SECOND),
      (@op9,  31.200000, 29.917000, NOW(3) - INTERVAL 25 MINUTE),
      (@op10, 31.199000, 29.922000, NOW(3) - INTERVAL 40 MINUTE),
      (@op11, 31.203500, 29.916500, NOW(3) - INTERVAL 15 MINUTE),
      (@op12, 31.196500, 29.913000, NOW(3) - INTERVAL 50 MINUTE)
ON DUPLICATE KEY UPDATE
                     latitude    = VALUES(latitude),
                     longitude   = VALUES(longitude),
                     recorded_at = VALUES(recorded_at);

-- 8. Duty Sessions (active shifts for available/busy operators; closed shifts for off-duty)
INSERT INTO duty_sessions (operator_id, started_at, ended_at) VALUES
      (@op1,  NOW(3) - INTERVAL 90 MINUTE, NULL),
      (@op2,  NOW(3) - INTERVAL 85 MINUTE, NULL),
      (@op3,  NOW(3) - INTERVAL 80 MINUTE, NULL),
      (@op4,  NOW(3) - INTERVAL 75 MINUTE, NULL),
      (@op5,  NOW(3) - INTERVAL 70 MINUTE, NULL),
      (@op6,  NOW(3) - INTERVAL 65 MINUTE, NULL),
      (@op7,  NOW(3) - INTERVAL 60 MINUTE, NULL),
      (@op8,  NOW(3) - INTERVAL 55 MINUTE, NULL),
      (@op9,  NOW(3) - INTERVAL 180 MINUTE, NOW(3) - INTERVAL 25 MINUTE),
      (@op10, NOW(3) - INTERVAL 200 MINUTE, NOW(3) - INTERVAL 40 MINUTE),
      (@op11, NOW(3) - INTERVAL 120 MINUTE, NOW(3) - INTERVAL 15 MINUTE),
      (@op12, NOW(3) - INTERVAL 210 MINUTE, NOW(3) - INTERVAL 50 MINUTE);

-- 9. Incidents
-- 9a. Active / Historical sample incidents (assigned, arrived, resolved)
INSERT INTO incidents (
    reporter_id, operator_id, severity, latitude, longitude, description,
    status, created_at, assigned_at, arrived_at, resolved_at
) VALUES
      (@c1, @op1, 4, 31.202200, 29.919100, 'Vehicle collision blocking intersection',
       'assigned', NOW(3) - INTERVAL 10 MINUTE, NOW(3) - INTERVAL 8 MINUTE, NULL, NULL),

      (@c2, @op2, 5, 31.204100, 29.921200, 'Smoke and sparks from electrical panel',
       'arrived',  NOW(3) - INTERVAL 15 MINUTE, NOW(3) - INTERVAL 13 MINUTE, NOW(3) - INTERVAL 4 MINUTE, NULL),

      (@c3, @op3, 3, 31.199500, 29.916200, 'Fainting case near public transit stop',
       'resolved', NOW(3) - INTERVAL 45 MINUTE, NOW(3) - INTERVAL 42 MINUTE, NOW(3) - INTERVAL 34 MINUTE, NOW(3) - INTERVAL 26 MINUTE),

      (@c4, @op4, 2, 31.205800, 29.923100, 'Flooded street after pipe rupture',
       'resolved', NOW(3) - INTERVAL 60 MINUTE, NOW(3) - INTERVAL 55 MINUTE, NOW(3) - INTERVAL 46 MINUTE, NOW(3) - INTERVAL 38 MINUTE);

-- 9b. 60 PENDING incidents across the last 30 minutes
INSERT INTO incidents (reporter_id, severity, latitude, longitude, description, created_at) VALUES
            (@c1, 4, 31.206710, 29.917134, 'Multiple injuries after a collision with a bus', NOW(3) - INTERVAL 28 MINUTE),
            (@c2, 4, 31.199939, 29.927452, 'Armed man threatening people near the market', NOW(3) - INTERVAL 27 MINUTE),
            (@c3, 1, 31.198659, 29.927651, 'Broken traffic light causing congestion', NOW(3) - INTERVAL 16 MINUTE),
            (@c4, 2, 31.200424, 29.908733, 'Small fire in a trash bin on the street', NOW(3) - INTERVAL 24 MINUTE),
            (@c5, 4, 31.193422, 29.909227, 'Multiple injuries after a collision with a bus', NOW(3) - INTERVAL 28 MINUTE),
            (@c6, 1, 31.203169, 29.923263, 'Broken traffic light causing congestion', NOW(3) - INTERVAL 15 MINUTE),
            (@c7, 3, 31.193663, 29.926770, 'Car accident, two vehicles, one person hurt', NOW(3) - INTERVAL 20 MINUTE),
            (@c8, 3, 31.203713, 29.922360, 'Gas smell reported in a residential building', NOW(3) - INTERVAL 8 MINUTE),
            (@c9, 3, 31.201176, 29.922265, 'Person collapsed on the sidewalk, conscious', NOW(3) - INTERVAL 17 MINUTE),
            (@c10, 1, 31.205496, 29.918740, 'Broken traffic light causing congestion', NOW(3) - INTERVAL 25 MINUTE),
            (@c1, 3, 31.207020, 29.917294, 'Person collapsed on the sidewalk, conscious', NOW(3) - INTERVAL 26 MINUTE),
            (@c2, 2, 31.195943, 29.908895, 'Water pipe burst flooding the sidewalk', NOW(3) - INTERVAL 14 MINUTE),
            (@c3, 2, 31.205564, 29.927666, 'Fight between two people outside a cafe', NOW(3) - INTERVAL 29 MINUTE),
            (@c4, 2, 31.194697, 29.922746, 'Lost child reported near the tram stop', NOW(3) - INTERVAL 16 MINUTE),
            (@c5, 4, 31.204901, 29.918640, 'Building balcony partially collapsed', NOW(3) - INTERVAL 17 MINUTE),
            (@c6, 2, 31.203050, 29.908906, 'Fight between two people outside a cafe', NOW(3) - INTERVAL 10 MINUTE),
            (@c7, 1, 31.199338, 29.925250, 'Broken traffic light causing congestion', NOW(3) - INTERVAL 22 MINUTE),
            (@c8, 4, 31.203997, 29.928407, 'Armed man threatening people near the market', NOW(3) - INTERVAL 14 MINUTE),
            (@c9, 2, 31.207695, 29.912044, 'Lost child reported near the tram stop', NOW(3) - INTERVAL 26 MINUTE),
            (@c10, 2, 31.204204, 29.927943, 'Fight between two people outside a cafe', NOW(3) - INTERVAL 28 MINUTE),
            (@c1, 1, 31.200072, 29.910230, 'Broken traffic light causing congestion', NOW(3) - INTERVAL 4 MINUTE),
            (@c2, 1, 31.199189, 29.908495, 'Minor fender bender, no injuries', NOW(3) - INTERVAL 14 MINUTE),
            (@c3, 5, 31.201552, 29.927776, 'Major fire in a residential building, people trapped', NOW(3) - INTERVAL 19 MINUTE),
            (@c4, 2, 31.205388, 29.913405, 'Water pipe burst flooding the sidewalk', NOW(3) - INTERVAL 1 MINUTE),
            (@c5, 2, 31.204633, 29.928284, 'Fight between two people outside a cafe', NOW(3) - INTERVAL 4 MINUTE),
            (@c6, 3, 31.191192, 29.922156, 'Gas smell reported in a residential building', NOW(3) - INTERVAL 24 MINUTE),
            (@c7, 2, 31.207772, 29.926275, 'Small fire in a trash bin on the street', NOW(3) - INTERVAL 17 MINUTE),
            (@c8, 4, 31.195113, 29.920547, 'Multiple injuries after a collision with a bus', NOW(3) - INTERVAL 28 MINUTE),
            (@c9, 1, 31.203566, 29.914304, 'Broken traffic light causing congestion', NOW(3) - INTERVAL 21 MINUTE),
            (@c10, 1, 31.193982, 29.911042, 'Abandoned vehicle blocking a side street', NOW(3) - INTERVAL 9 MINUTE),
            (@c1, 1, 31.200239, 29.916399, 'Suspicious person near the building', NOW(3) - INTERVAL 16 MINUTE),
            (@c2, 1, 31.205624, 29.916096, 'Minor fender bender, no injuries', NOW(3) - INTERVAL 12 MINUTE),
            (@c3, 5, 31.207080, 29.909279, 'Collapsed wall with people under the debris', NOW(3) - INTERVAL 20 MINUTE),
            (@c4, 4, 31.197461, 29.924360, 'Serious car crash, driver trapped', NOW(3) - INTERVAL 0 MINUTE),
            (@c5, 5, 31.200287, 29.915083, 'Collapsed wall with people under the debris', NOW(3) - INTERVAL 14 MINUTE),
            (@c6, 3, 31.196969, 29.910749, 'Robbery attempt reported at a pharmacy', NOW(3) - INTERVAL 18 MINUTE),
            (@c7, 5, 31.202235, 29.911785, 'Hostage situation reported in a bank', NOW(3) - INTERVAL 16 MINUTE),
            (@c8, 2, 31.194826, 29.921290, 'Lost child reported near the tram stop', NOW(3) - INTERVAL 19 MINUTE),
            (@c9, 5, 31.195300, 29.923129, 'Hostage situation reported in a bank', NOW(3) - INTERVAL 12 MINUTE),
            (@c10, 1, 31.191715, 29.921792, 'Suspicious person near the building', NOW(3) - INTERVAL 1 MINUTE),
            (@c1, 4, 31.202768, 29.927750, 'Serious car crash, driver trapped', NOW(3) - INTERVAL 14 MINUTE),
            (@c2, 1, 31.206726, 29.921658, 'Broken traffic light causing congestion', NOW(3) - INTERVAL 22 MINUTE),
            (@c3, 2, 31.203315, 29.908630, 'Water pipe burst flooding the sidewalk', NOW(3) - INTERVAL 6 MINUTE),
            (@c4, 2, 31.205237, 29.919054, 'Small fire in a trash bin on the street', NOW(3) - INTERVAL 5 MINUTE),
            (@c5, 3, 31.203002, 29.912106, 'Person collapsed on the sidewalk, conscious', NOW(3) - INTERVAL 13 MINUTE),
            (@c6, 3, 31.200694, 29.926429, 'Robbery attempt reported at a pharmacy', NOW(3) - INTERVAL 9 MINUTE),
            (@c7, 4, 31.194470, 29.911869, 'Building balcony partially collapsed', NOW(3) - INTERVAL 15 MINUTE),
            (@c8, 4, 31.209086, 29.925315, 'Armed man threatening people near the market', NOW(3) - INTERVAL 14 MINUTE),
            (@c9, 3, 31.194285, 29.919106, 'Robbery attempt reported at a pharmacy', NOW(3) - INTERVAL 3 MINUTE),
            (@c10, 2, 31.200591, 29.919219, 'Fight between two people outside a cafe', NOW(3) - INTERVAL 26 MINUTE),
            (@c1, 3, 31.192802, 29.912701, 'Car accident, two vehicles, one person hurt', NOW(3) - INTERVAL 2 MINUTE),
            (@c2, 3, 31.206915, 29.921759, 'Robbery attempt reported at a pharmacy', NOW(3) - INTERVAL 17 MINUTE),
            (@c3, 3, 31.205200, 29.926039, 'Smoke coming from a ground-floor apartment', NOW(3) - INTERVAL 0 MINUTE),
            (@c4, 2, 31.197435, 29.911492, 'Water pipe burst flooding the sidewalk', NOW(3) - INTERVAL 21 MINUTE),
            (@c5, 1, 31.201402, 29.919506, 'Minor fender bender, no injuries', NOW(3) - INTERVAL 19 MINUTE),
            (@c6, 3, 31.203988, 29.919872, 'Gas smell reported in a residential building', NOW(3) - INTERVAL 23 MINUTE),
            (@c7, 5, 31.194960, 29.914389, 'Collapsed wall with people under the debris', NOW(3) - INTERVAL 21 MINUTE),
            (@c8, 3, 31.201103, 29.910331, 'Person collapsed on the sidewalk, conscious', NOW(3) - INTERVAL 3 MINUTE),
            (@c9, 2, 31.208288, 29.911797, 'Shop alarm ringing, door looks forced', NOW(3) - INTERVAL 24 MINUTE),
            (@c10, 1, 31.197513, 29.925049, 'Minor fender bender, no injuries', NOW(3) - INTERVAL 16 MINUTE);
-- V2__seed_priority_config.sql
INSERT INTO severity_weights (severity, weight)
VALUES (1, 10.00),
       (2, 25.00),
       (3, 45.00),
       (4, 70.00),
       (5, 100.00) AS new_row
ON DUPLICATE KEY
UPDATE weight = new_row.weight;

INSERT INTO system_config (config_key, config_value, description)
VALUES ('aging_rate_per_min', '25.00', 'Priority points added per minute an incident waits in pending status'),
       ('candidate_limit', '5',
        'Number of nearest available operators evaluated by find_candidate_operators') AS new_row
ON DUPLICATE KEY
UPDATE
    config_value = new_row.config_value,
    description = new_row.description;

-- V13__routing_config.sql
-- Speed used for the ETA of GET /api/incidents/{id}/route. 120 km/h is the value of the course simulation.
INSERT INTO system_config (config_key, config_value, description)
VALUES ('operator_speed_kmh', '120', 'Unit speed in km/h (whole number) used to calculate the arrival time') AS new_row
ON DUPLICATE KEY
UPDATE
    config_value = new_row.config_value,
    description = new_row.description;

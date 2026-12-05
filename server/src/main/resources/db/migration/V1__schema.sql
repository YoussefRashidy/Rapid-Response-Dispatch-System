-- V1__schema.sql
-- 1. users
DROP DATABASE IF EXISTS dispatch;
CREATE DATABASE dispatch CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;
USE dispatch;

CREATE TABLE users (
       id            BIGINT NOT NULL AUTO_INCREMENT,
       role          ENUM('citizen', 'operator', 'admin') NOT NULL DEFAULT 'citizen',
       full_name     VARCHAR(120) NOT NULL,
       email         VARCHAR(255) NOT NULL,
       password_hash VARCHAR(255) NOT NULL,
       phone         VARCHAR(30)  NULL,
       created_at    DATETIME(3)  NOT NULL DEFAULT CURRENT_TIMESTAMP(3),

       PRIMARY KEY (id),
       CONSTRAINT uq_users_email UNIQUE (email),
       CONSTRAINT chk_users_full_name_not_blank CHECK (CHAR_LENGTH(TRIM(full_name)) > 0),
       CONSTRAINT chk_users_email_not_blank     CHECK (CHAR_LENGTH(TRIM(email)) > 0)
);

-- 2. Operators (1-to-1 extension of users where role = 'operator')
CREATE TABLE operators
(
    user_id      BIGINT      NOT NULL,
    status       ENUM('off_duty', 'available', 'busy') NOT NULL DEFAULT 'off_duty',
    callsign     VARCHAR(50) NOT NULL,
    last_seen_at DATETIME(3) NULL,
    PRIMARY KEY (user_id),
    CONSTRAINT uq_operators_callsign UNIQUE (callsign),
    CONSTRAINT fk_operators_user FOREIGN KEY (user_id) REFERENCES users (id) ON DELETE CASCADE,
    CONSTRAINT chk_operators_callsign_not_blank CHECK (CHAR_LENGTH(TRIM(callsign)) > 0)
);

-- 3. Severity Weights (Lookup table for 1-5 priority scores)
CREATE TABLE severity_weights
(
    severity TINYINT       NOT NULL,
    weight   DECIMAL(5, 2) NOT NULL,
    PRIMARY KEY (severity),
    CONSTRAINT chk_severity_range CHECK (severity >= 1 AND severity <= 5),
    CONSTRAINT chk_weight_positive CHECK (weight > 0)
);

-- 4. System Config (Temporary key-value operational settings)
CREATE TABLE system_config
(
    config_key   VARCHAR(100) NOT NULL,
    config_value VARCHAR(255) NOT NULL,
    description  VARCHAR(255) NULL,
    PRIMARY KEY (config_key),
    CONSTRAINT chk_config_key_not_blank CHECK (CHAR_LENGTH(TRIM(config_key)) > 0)
);

-- 5. Incidents (References users, severity_weights, and nullable operators)
CREATE TABLE incidents
(
    id          BIGINT        NOT NULL AUTO_INCREMENT,
    reporter_id BIGINT        NOT NULL,
    operator_id BIGINT NULL,
    severity    TINYINT       NOT NULL,
    latitude    DECIMAL(9, 6) NOT NULL,
    longitude   DECIMAL(9, 6) NOT NULL,
    description TEXT          NOT NULL,
    status      ENUM('pending', 'assigned', 'arrived', 'resolved') NOT NULL DEFAULT 'pending',
    created_at  DATETIME(3)   NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    assigned_at DATETIME(3)   NULL,
    arrived_at  DATETIME(3)   NULL,
    resolved_at DATETIME(3)   NULL,
    PRIMARY KEY (id),
    -- Pending-incident pick in assign_next_incident() and GET /api/admin/queue both filter
    -- on status = 'pending', a small share of all incidents once history builds up.
    INDEX idx_incidents_status (status),
    CONSTRAINT fk_incidents_reporter FOREIGN KEY (reporter_id) REFERENCES users (id),
    CONSTRAINT fk_incidents_operator FOREIGN KEY (operator_id) REFERENCES operators (user_id) ON DELETE RESTRICT,
    CONSTRAINT fk_incidents_severity FOREIGN KEY (severity) REFERENCES severity_weights (severity),
    CONSTRAINT chk_incidents_desc_not_blank CHECK (CHAR_LENGTH(TRIM(description)) > 0)
);

-- 6. Current Locations (1-to-1 current GPS position, isolated from operators row locks)
CREATE TABLE current_locations
(
    operator_id BIGINT        NOT NULL,
    latitude    DECIMAL(9, 6) NOT NULL,
    longitude   DECIMAL(9, 6) NOT NULL,
    recorded_at DATETIME(3)   NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    PRIMARY KEY (operator_id),

    INDEX idx_current_locations_box (latitude, longitude, recorded_at),
    CONSTRAINT fk_current_locations_operator FOREIGN KEY (operator_id) REFERENCES operators (user_id) ON DELETE CASCADE,
    CONSTRAINT chk_current_locations_lat CHECK (latitude BETWEEN -90 AND 90),
    CONSTRAINT chk_current_locations_lng CHECK (longitude BETWEEN -180 AND 180)
);

-- 7. Duty Sessions (Shift history for operators)
CREATE TABLE duty_sessions
(
    id          BIGINT NOT NULL AUTO_INCREMENT,
    operator_id BIGINT NOT NULL,
    started_at  DATETIME(3) NOT NULL DEFAULT CURRENT_TIMESTAMP(3),
    ended_at    DATETIME(3) NULL,
    PRIMARY KEY (id),
    CONSTRAINT fk_duty_sessions_operator FOREIGN KEY (operator_id) REFERENCES operators (user_id) ON DELETE CASCADE
);

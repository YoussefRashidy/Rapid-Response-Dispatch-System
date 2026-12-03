-- V1__schema.sql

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
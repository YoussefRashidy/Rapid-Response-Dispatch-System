ALTER TABLE current_locations
    MODIFY COLUMN latitude  DECIMAL(9, 6) NULL,
    MODIFY COLUMN longitude DECIMAL(9, 6) NULL;

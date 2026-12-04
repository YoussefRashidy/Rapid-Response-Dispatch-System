package com.team.dispatch.operator;

public enum Status {
    OFF_DUTY("off-duty"),
    AVAILABLE("available"),
    BUSY("busy");

    private final String dbValue;

    Status(String dbValue) {
        this.dbValue = dbValue;
    }

    public String dbValue() {
        return dbValue;
    }

    public static Status fromDb(String value) {
        if (value == null || value.isBlank()) {
            throw new IllegalArgumentException("Status value cannot be null or blank");
        }
        String normalized = value.trim().toLowerCase();
        for (Status status : values()) {
            if (status.dbValue.equals(normalized)) {
                return status;
            }
        }
        throw new IllegalArgumentException("Unknown status value: " + value);
    }

}

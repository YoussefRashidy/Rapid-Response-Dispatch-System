package com.team.dispatch.operator;

public enum Status {
    OFF_DUTY,
    AVAILABLE,
    BUSY;

    public String dbValue() {
        return name().toLowerCase();
    }

    public static Status fromDb(String value) {
        if (value == null || value.isBlank()) {
            throw new IllegalArgumentException("Status value cannot be null or blank");
        }
        return Status.valueOf(value.trim().toUpperCase());
    }
}

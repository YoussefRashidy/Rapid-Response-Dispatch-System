package com.team.dispatch.auth;

public enum Role {
    CITIZEN, OPERATOR, ADMIN;

    public String dbValue() {
        return name().toLowerCase();
    }

    public static Role fromDb(String value) {
        if (value == null || value.isBlank()) {
            throw new IllegalArgumentException("Role value cannot be null or blank");
        }
        return Role.valueOf(value.trim().toUpperCase());
    }
}
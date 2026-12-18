package com.team.dispatch.incident;

import java.math.BigDecimal;
import java.time.Instant;

// One row of the incidents table
public record Incident(
        long id,
        long reporterId,
        Long operatorId,
        int severity,
        BigDecimal latitude,
        BigDecimal longitude,
        String description,
        String status,
        Instant createdAt,
        Instant assignedAt,
        Instant arrivedAt,
        Instant resolvedAt,
        AssignedOperator operator) {

    // Who handles the incident: null while pending. The position is set only while the incident is active
    public record AssignedOperator(
            String fullName,
            String callsign,
            BigDecimal latitude,
            BigDecimal longitude,
            Instant positionAt) {
    }
}
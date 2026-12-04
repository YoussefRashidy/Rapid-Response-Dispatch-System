package com.team.dispatch.incident;

import java.math.BigDecimal;
import java.time.LocalDateTime;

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
        LocalDateTime createdAt,
        LocalDateTime assignedAt,
        LocalDateTime arrivedAt,
        LocalDateTime resolvedAt) {
}
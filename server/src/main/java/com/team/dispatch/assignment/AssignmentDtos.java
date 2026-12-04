package com.team.dispatch.assignment;

import java.math.BigDecimal;
import java.time.LocalDateTime;

public class AssignmentDtos {
    private AssignmentDtos() {
    }

    public record QueueItemResponse(
            long id,
            long reporterId,
            int severity,
            BigDecimal baseWeight,
            BigDecimal latitude,
            BigDecimal longitude,
            String description,
            LocalDateTime createdAt,
            double waitSeconds,
            BigDecimal effectivePriority
    ) {
    }

    public record AssignmentResult(Long incidentId, Long operatorId, String status) {

    }
}

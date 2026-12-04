package com.team.dispatch.incident;
import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Digits;
import jakarta.validation.constraints.Max;
import jakarta.validation.constraints.Min;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;

import java.math.BigDecimal;
import java.time.LocalDateTime;

public final class IncidentDtos {

    public record ReportIncidentRequest(
            @NotNull @DecimalMin("-90.0") @DecimalMax("90.0") @Digits(integer = 3, fraction = 6)
            BigDecimal latitude,
            @NotNull @DecimalMin("-180.0") @DecimalMax("180.0") @Digits(integer = 3, fraction = 6)
            BigDecimal longitude,
            @NotNull @Min(1) @Max(5)
            Integer severity,
            @NotBlank @Size(max = 500)
            String description) {
    }

    public record IncidentResponse(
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

        public static IncidentResponse from(Incident i) {
            return new IncidentResponse(
                    i.id(), i.reporterId(), i.operatorId(), i.severity(),
                    i.latitude(), i.longitude(), i.description(), i.status(),
                    i.createdAt(), i.assignedAt(), i.arrivedAt(), i.resolvedAt());
        }
    }
}
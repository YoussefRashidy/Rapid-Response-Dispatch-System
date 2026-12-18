package com.team.dispatch.operator;

import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.Digits;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.Size;

import java.math.BigDecimal;
import java.time.Instant;

public final class OperatorDtos {


    public record PromoteOperatorRequest(
            @NotNull @Positive Long userId,
            @NotBlank @Size(max = 50) String callsign) {
    }

    public record LocationRequest(
            @NotNull @DecimalMin("-90.0") @DecimalMax("90.0") @Digits(integer = 3, fraction = 6)
            BigDecimal latitude,
            @NotNull @DecimalMin("-180.0") @DecimalMax("180.0") @Digits(integer = 3, fraction = 6)
            BigDecimal longitude) {
    }

    public record OperatorResponse(
            long userId,
            String callsign,
            Status status,
            boolean pendingOffDuty,
            BigDecimal latitude,
            BigDecimal longitude,
            Instant lastRecordedAt) {
    }

    // What the operator app shows about the logged-in operator
    public record MyOperatorResponse(
            long userId,
            String callsign,
            Status status,
            boolean pendingOffDuty,
            BigDecimal latitude,
            BigDecimal longitude,
            Instant lastRecordedAt,
            int completedToday) {

        public static MyOperatorResponse from(OperatorResponse o, int completedToday) {
            return new MyOperatorResponse(
                    o.userId(), o.callsign(), o.status(), o.pendingOffDuty(),
                    o.latitude(), o.longitude(), o.lastRecordedAt(), completedToday);
        }
    }

    public record DutyOnResponse(
            long sessionId,
            Status status,
            Long assignedIncidentId) {
    }

    public record DutyOffResponse(
            Status status,
            boolean pendingOffDuty,
            String message) {
    }

    public record LocationResponse(
            BigDecimal latitude,
            BigDecimal longitude,
            Instant recordedAt) {
    }

    public record ArriveResponse(
            long incidentId,
            String status,
            Instant arrivedAt) {
    }

    public record ResolveResponse(
            long resolvedIncidentId,
            Instant resolvedAt,
            Status operatorStatus,
            boolean wentOffDuty,
            Long nextAssignedIncidentId) {
    }
}
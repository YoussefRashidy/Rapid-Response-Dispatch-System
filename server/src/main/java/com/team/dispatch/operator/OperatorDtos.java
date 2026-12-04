package com.team.dispatch.operator;

import jakarta.validation.constraints.DecimalMax;
import jakarta.validation.constraints.DecimalMin;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Positive;
import jakarta.validation.constraints.Size;

import java.math.BigDecimal;
import java.time.Instant;

public class OperatorDtos {

    public record OperatorResponse(
            long id,
            String name,
            BigDecimal latitude,
            BigDecimal longitude,
            Instant recordedAt
    ) {
    }

    public record CreateOperatorRequest(
            @Positive long id,
            @NotBlank @Size(max = 50) String callsign
    ) {
    }

    public record UpdateStatusRequest(
            @Positive long id,
            @NotNull Status status
    ) {
    }

    public record UpdateLocationRequest(
            @Positive long id,
            @NotNull @DecimalMin("-90.0") @DecimalMax("90.0") BigDecimal latitude,
            @NotNull @DecimalMin("-180.0") @DecimalMax("180.0") BigDecimal longitude
    ) {
    }

}

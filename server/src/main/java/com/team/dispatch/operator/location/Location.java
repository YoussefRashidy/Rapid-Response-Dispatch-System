package com.team.dispatch.operator.location;

import java.math.BigDecimal;
import java.time.Instant;

public record Location(Long operatorId, BigDecimal latitude, BigDecimal longitude, Instant recordedAt) {
}

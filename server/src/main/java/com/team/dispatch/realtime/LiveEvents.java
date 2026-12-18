package com.team.dispatch.realtime;

import java.math.BigDecimal;
import java.time.Instant;

/** Published by the services after the database change. LivePublisher turns them into messages. */
public final class LiveEvents {

    private LiveEvents() {
    }

    public record IncidentChanged(long incidentId) {
    }

    public record IncidentAssigned(long incidentId, long operatorId) {
    }

    public record OperatorChanged(long operatorId) {
    }

    public record OperatorMoved(long operatorId, BigDecimal latitude, BigDecimal longitude, Instant recordedAt) {
    }
}

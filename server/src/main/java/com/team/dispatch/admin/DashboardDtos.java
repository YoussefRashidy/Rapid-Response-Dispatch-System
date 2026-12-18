package com.team.dispatch.admin;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.List;

public final class DashboardDtos {

    private DashboardDtos() {
    }

    public record LiveCounts(
            int activeIncidents,
            int waitingIncidents,
            int availableUnits,
            int busyUnits,
            int onDutyUnits) {
    }

    // All null when no operator arrived anywhere in the window
    public record ResponseTime(
            Double averageSeconds,
            Double minSeconds,
            Double maxSeconds,
            int arrivedIncidents) {
    }

    // Both are fractions from 0 to 1, and null when nobody was on duty
    public record Utilization(
            Double now,          // busy units / on-duty units, at this moment
            Double overTime) {   // mission time / on-duty time, inside the window
    }

    public record HourlyCount(Instant hour, int incidents) {
    }

    public record StatsResponse(
            Instant from,
            Instant to,
            LiveCounts counts,
            ResponseTime responseTime,
            Utilization utilization,
            List<HourlyCount> incidentsPerHour) {
    }

    // Declared in lifecycle order. The order also decides which event is newer when times are equal
    public enum FeedEventType {
        REPORTED, ASSIGNED, ARRIVED, RESOLVED
    }

    public record FeedEvent(
            String id,           // "<incident id>-<type>", the same for live and loaded events
            FeedEventType type,
            Instant at,
            long incidentId,
            int severity,
            String incidentStatus,
            BigDecimal latitude,
            BigDecimal longitude,
            String operatorCallsign) {
    }

    public record FeedResponse(
            List<FeedEvent> events,
            String nextCursor) { // null on the last page
    }
}

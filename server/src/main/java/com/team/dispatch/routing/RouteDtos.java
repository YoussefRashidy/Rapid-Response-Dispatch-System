package com.team.dispatch.routing;

import java.math.BigDecimal;
import java.util.List;

public final class RouteDtos {

    private RouteDtos() {
    }

    /** A GeoJSON line, which map libraries draw as it is. Each point is [longitude, latitude]. */
    public record LineString(String type, List<List<BigDecimal>> coordinates) {

        static LineString between(BigDecimal fromLat, BigDecimal fromLng, BigDecimal toLat, BigDecimal toLng) {
            return new LineString("LineString", List.of(List.of(fromLng, fromLat), List.of(toLng, toLat)));
        }
    }

    public record RouteResponse(
            long incidentId,
            long distanceMeters,
            long etaSeconds,
            boolean approximate, // true: a straight line, because no street route was available
            LineString line) {
    }
}

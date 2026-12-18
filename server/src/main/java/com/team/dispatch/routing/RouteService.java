package com.team.dispatch.routing;

import com.team.dispatch.admin.SystemConfigDao;
import com.team.dispatch.common.ApiException;
import com.team.dispatch.incident.Incident.AssignedOperator;
import com.team.dispatch.incident.IncidentDtos.IncidentResponse;
import com.team.dispatch.incident.IncidentService;
import com.team.dispatch.routing.RouteDtos.LineString;
import com.team.dispatch.routing.RouteDtos.RouteResponse;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;

import java.math.BigDecimal;

/** The way from the unit to its incident, and how long it takes at the configured speed. */
@Service
public class RouteService {

    private static final String SPEED_KEY = "operator_speed_kmh";
    private static final int DEFAULT_SPEED_KMH = 120;
    private static final double EARTH_RADIUS_METERS = 6_370_986; // the value ST_Distance_Sphere uses

    private final IncidentService incidentService;
    private final OsrmClient osrmClient;
    private final SystemConfigDao systemConfigDao;

    public RouteService(IncidentService incidentService, OsrmClient osrmClient, SystemConfigDao systemConfigDao) {
        this.incidentService = incidentService;
        this.osrmClient = osrmClient;
        this.systemConfigDao = systemConfigDao;
    }

    public RouteResponse getRoute(long incidentId, long userId, boolean isAdmin) {
        IncidentResponse incident = incidentService.getById(incidentId, userId, isAdmin); // checks the access
        AssignedOperator unit = incident.operator();
        if (!"assigned".equals(incident.status()) || unit == null || unit.latitude() == null) {
            throw new ApiException(HttpStatus.CONFLICT, "No unit is on the way to this incident");
        }
        return osrmClient.findRoute(unit.latitude(), unit.longitude(), incident.latitude(), incident.longitude())
                .map(route -> response(incidentId, route.distance(), false, route.geometry()))
                .orElseGet(() -> straightLine(incident, unit));
    }

    private RouteResponse straightLine(IncidentResponse incident, AssignedOperator unit) {
        return response(
                incident.id(),
                metersBetween(unit.latitude(), unit.longitude(), incident.latitude(), incident.longitude()),
                true,
                LineString.between(unit.latitude(), unit.longitude(), incident.latitude(), incident.longitude()));
    }

    private RouteResponse response(long incidentId, double meters, boolean approximate, LineString line) {
        int configured = systemConfigDao.getInt(SPEED_KEY, DEFAULT_SPEED_KMH);
        int speedKmh = configured > 0 ? configured : DEFAULT_SPEED_KMH;
        long seconds = (long) Math.ceil(meters * 3.6 / speedKmh);
        return new RouteResponse(incidentId, Math.round(meters), seconds, approximate, line);
    }

    /** Haversine distance. */
    static double metersBetween(BigDecimal lat1, BigDecimal lng1, BigDecimal lat2, BigDecimal lng2) {
        double fromLat = Math.toRadians(lat1.doubleValue());
        double toLat = Math.toRadians(lat2.doubleValue());
        double halfLat = (toLat - fromLat) / 2;
        double halfLng = Math.toRadians(lng2.doubleValue() - lng1.doubleValue()) / 2;
        double a = Math.pow(Math.sin(halfLat), 2)
                + Math.cos(fromLat) * Math.cos(toLat) * Math.pow(Math.sin(halfLng), 2);
        return 2 * EARTH_RADIUS_METERS * Math.asin(Math.min(1, Math.sqrt(a)));
    }
}

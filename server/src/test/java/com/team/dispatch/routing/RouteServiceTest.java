package com.team.dispatch.routing;

import com.sun.net.httpserver.HttpServer;
import com.team.dispatch.admin.SystemConfigDao;
import com.team.dispatch.common.ApiException;
import com.team.dispatch.incident.Incident.AssignedOperator;
import com.team.dispatch.incident.IncidentDtos.IncidentResponse;
import com.team.dispatch.incident.IncidentService;
import com.team.dispatch.routing.RouteDtos.RouteResponse;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;

import java.io.IOException;
import java.math.BigDecimal;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.Executors;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

/** Runs against a small HTTP server that answers like OSRM. */
class RouteServiceTest {

    private static final String STREETS = """
            {"code":"Ok","waypoints":[],"routes":[{"distance":2000.4,"duration":300,"legs":[],
             "geometry":{"type":"LineString","coordinates":[[29.9,31.2],[29.905,31.201],[29.91,31.2]]}}]}""";

    private final IncidentService incidents = mock(IncidentService.class);
    private final SystemConfigDao config = mock(SystemConfigDao.class);
    private final List<String> requests = new CopyOnWriteArrayList<>();

    private HttpServer osrm;
    private volatile int status = 200;
    private volatile String body = STREETS;
    private volatile long delayMillis;

    @BeforeEach
    void start() throws IOException {
        osrm = HttpServer.create(new InetSocketAddress(InetAddress.getLoopbackAddress(), 0), 0);
        osrm.setExecutor(Executors.newVirtualThreadPerTaskExecutor());
        osrm.createContext("/", exchange -> {
            requests.add(exchange.getRequestURI().toString());
            try {
                Thread.sleep(delayMillis);
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
            }
            byte[] bytes = body.getBytes(StandardCharsets.UTF_8);
            exchange.getResponseHeaders().add("Content-Type", "application/json; charset=UTF-8");
            exchange.sendResponseHeaders(status, bytes.length);
            exchange.getResponseBody().write(bytes);
            exchange.close();
        });
        osrm.start();
        when(config.getInt(eq("operator_speed_kmh"), anyInt())).thenReturn(120);
        when(incidents.getById(42, 3, false)).thenReturn(incident("assigned"));
    }

    @AfterEach
    void stop() {
        osrm.stop(0);
    }

    private RouteService service(Duration pause) {
        String url = "http://127.0.0.1:" + osrm.getAddress().getPort();
        return new RouteService(incidents, new OsrmClient(url, Duration.ofMillis(300), pause), config);
    }

    @Test
    void returnsTheStreetRoute() {
        RouteResponse route = service(Duration.ZERO).getRoute(42, 3, false);

        assertFalse(route.approximate());
        assertEquals(2000, route.distanceMeters());
        assertEquals(61, route.etaSeconds()); // 2000.4 m at 33.3 m/s, rounded up
        assertEquals(3, route.line().coordinates().size());
        assertTrue(requests.getFirst().startsWith("/route/v1/driving/29.900000,31.200000;29.910000,31.200000?"),
                requests.getFirst());
    }

    @Test
    void usesTheConfiguredSpeed() {
        when(config.getInt(eq("operator_speed_kmh"), anyInt())).thenReturn(60);
        assertEquals(121, service(Duration.ZERO).getRoute(42, 3, false).etaSeconds());
        when(config.getInt(eq("operator_speed_kmh"), anyInt())).thenReturn(0); // a wrong setting
        assertEquals(61, service(Duration.ZERO).getRoute(42, 3, false).etaSeconds());
    }

    @Test
    void everyProblemGivesAStraightLine() {
        RouteService service = service(Duration.ZERO);

        status = 400;
        body = "{\"code\":\"NoSegment\"}";
        assertStraight(service.getRoute(42, 3, false));
        status = 500;
        assertStraight(service.getRoute(42, 3, false));
        status = 200;
        body = "not json";
        assertStraight(service.getRoute(42, 3, false));
        body = STREETS;
        delayMillis = 1000; // longer than the timeout
        assertStraight(service.getRoute(42, 3, false));
        osrm.stop(0);
        assertStraight(service.getRoute(42, 3, false));
    }

    @Test
    void pausesAfterAFailureAndThenRecovers() throws InterruptedException {
        RouteService service = service(Duration.ofMillis(500));
        status = 500;
        service.getRoute(42, 3, false);
        status = 200;
        assertStraight(service.getRoute(42, 3, false));
        assertEquals(1, requests.size()); // the second call did not ask OSRM

        Thread.sleep(550);
        assertFalse(service.getRoute(42, 3, false).approximate());
    }

    @Test
    void noRouteUnlessAUnitIsOnTheWay() {
        for (String other : List.of("pending", "arrived", "resolved")) {
            when(incidents.getById(42, 3, false)).thenReturn(incident(other));
            assertEquals(409, assertThrows(ApiException.class,
                    () -> service(Duration.ZERO).getRoute(42, 3, false)).getStatus().value());
        }
        assertEquals(0, requests.size());
    }

    private static void assertStraight(RouteResponse route) {
        assertTrue(route.approximate());
        assertEquals(951, route.distanceMeters());
        assertEquals(29, route.etaSeconds());
        assertEquals(2, route.line().coordinates().size());
    }

    private static IncidentResponse incident(String status) {
        BigDecimal lat = new BigDecimal("31.200000");
        Instant at = Instant.parse("2026-12-18T10:00:00Z");
        return new IncidentResponse(42, 3, 7L, 5, lat, new BigDecimal("29.910000"), "Collision", status, at, at,
                null, null, new AssignedOperator("Alex Rivera", "OP-7", lat, new BigDecimal("29.900000"), at));
    }
}

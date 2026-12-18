package com.team.dispatch.routing;

import com.team.dispatch.routing.RouteDtos.LineString;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.client.JdkClientHttpRequestFactory;
import org.springframework.stereotype.Component;
import org.springframework.web.client.HttpClientErrorException;
import org.springframework.web.client.RestClient;
import org.springframework.web.client.RestClientException;

import java.math.BigDecimal;
import java.net.URI;
import java.net.http.HttpClient;
import java.time.Duration;
import java.util.List;
import java.util.Optional;

/** Asks OSRM for the street route. Every problem gives an empty result, so a mission works without it. */
@Component
public class OsrmClient {

    private static final Logger log = LoggerFactory.getLogger(OsrmClient.class);

    // OSRM moves each point to the nearest street. Farther than this, the route would be for another place
    private static final int MAX_METERS_TO_STREET = 1000;

    record StreetRoute(double distance, LineString geometry) {
    }

    private record OsrmResponse(String code, List<StreetRoute> routes) {
    }

    private final RestClient client;
    private final String baseUrl;
    private final long pauseNanos;

    private volatile Long failedAt; // System.nanoTime() of the last failure, or null

    public OsrmClient(@Value("${app.routing.osrm-url:http://localhost:5001}") String baseUrl,
                      @Value("${app.routing.timeout:1s}") Duration timeout,
                      @Value("${app.routing.pause-after-failure:10s}") Duration pauseAfterFailure) {
        JdkClientHttpRequestFactory requests = new JdkClientHttpRequestFactory(
                HttpClient.newBuilder().version(HttpClient.Version.HTTP_1_1).connectTimeout(timeout).build());
        requests.setReadTimeout(timeout);
        this.client = RestClient.builder().requestFactory(requests).build();
        this.baseUrl = baseUrl;
        this.pauseNanos = pauseAfterFailure.toNanos();
    }

    Optional<StreetRoute> findRoute(BigDecimal fromLat, BigDecimal fromLng, BigDecimal toLat, BigDecimal toLng) {
        // While OSRM is down, do not make every request wait for the timeout
        Long lastFailure = failedAt;
        if (lastFailure != null && System.nanoTime() - lastFailure < pauseNanos) {
            return Optional.empty();
        }
        URI uri = URI.create("%s/route/v1/driving/%s,%s;%s,%s?overview=full&geometries=geojson&radiuses=%d;%d".formatted(
                baseUrl, fromLng.toPlainString(), fromLat.toPlainString(), toLng.toPlainString(), toLat.toPlainString(),
                MAX_METERS_TO_STREET, MAX_METERS_TO_STREET));
        try {
            OsrmResponse response = client.get().uri(uri).retrieve().body(OsrmResponse.class);
            failedAt = null;
            if (response == null || !"Ok".equals(response.code()) || response.routes().isEmpty()) {
                return Optional.empty();
            }
            return Optional.of(response.routes().getFirst());
        } catch (HttpClientErrorException e) {
            failedAt = null;
            return Optional.empty(); // OSRM works, but there is no street nearby or no way between the points
        } catch (RestClientException e) {
            failedAt = System.nanoTime();
            log.warn("OSRM is not available, using straight lines: {}", e.getMessage());
            return Optional.empty();
        }
    }
}

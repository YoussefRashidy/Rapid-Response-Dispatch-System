package com.team.dispatch.incident;

import com.team.dispatch.incident.IncidentDtos.IncidentResponse;
import com.team.dispatch.incident.IncidentDtos.ReportIncidentRequest;
import com.team.dispatch.routing.RouteDtos.RouteResponse;
import com.team.dispatch.routing.RouteService;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

@RestController
@RequestMapping("/api/incidents")
public class IncidentController {

    private final IncidentService incidentService;
    private final RouteService routeService;

    public IncidentController(IncidentService incidentService, RouteService routeService) {
        this.incidentService = incidentService;
        this.routeService = routeService;
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    public IncidentResponse report(@Valid @RequestBody ReportIncidentRequest request, Authentication authentication) {
        return incidentService.report(currentUserId(authentication), request);
    }

    @GetMapping("/mine")
    public List<IncidentResponse> mine(Authentication authentication) {
        return incidentService.getMine(currentUserId(authentication));
    }

    @GetMapping("/{id}")
    public IncidentResponse getById(@PathVariable long id, Authentication authentication) {
        return incidentService.getById(id, currentUserId(authentication), isAdmin(authentication));
    }

    // From the unit to the incident, only while the unit is on the way (409 otherwise)
    @GetMapping("/{id}/route")
    public RouteResponse getRoute(@PathVariable long id, Authentication authentication) {
        return routeService.getRoute(id, currentUserId(authentication), isAdmin(authentication));
    }

    private static long currentUserId(Authentication authentication) {
        return (Long) authentication.getPrincipal();
    }

    private static boolean isAdmin(Authentication authentication) {
        return authentication.getAuthorities().contains(new SimpleGrantedAuthority("ROLE_ADMIN"));
    }
}
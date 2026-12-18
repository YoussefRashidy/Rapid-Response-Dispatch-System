package com.team.dispatch.admin;

import com.team.dispatch.admin.DashboardDtos.FeedResponse;
import com.team.dispatch.admin.DashboardDtos.StatsResponse;
import com.team.dispatch.incident.IncidentDtos.IncidentResponse;
import com.team.dispatch.incident.IncidentService;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

import java.time.Instant;
import java.util.List;

@RestController
@RequestMapping("/api/admin")
public class DashboardController {

    private final DashboardService dashboardService;
    private final IncidentService incidentService;

    public DashboardController(DashboardService dashboardService, IncidentService incidentService) {
        this.dashboardService = dashboardService;
        this.incidentService = incidentService;
    }

    @GetMapping("/incidents/active")
    public List<IncidentResponse> activeIncidents() {
        return incidentService.getActive();
    }

    // Times are UTC, for example ?from=2026-12-18T10:00:00Z&to=2026-12-18T10:08:00Z
    @GetMapping("/stats")
    public StatsResponse stats(@RequestParam(required = false) Instant from,
                               @RequestParam(required = false) Instant to) {
        return dashboardService.getStats(from, to);
    }

    // Pass the previous page's nextCursor as 'before' to load older events
    @GetMapping("/feed")
    public FeedResponse feed(@RequestParam(required = false) String before,
                             @RequestParam(defaultValue = "50") int limit) {
        return dashboardService.getFeed(before, limit);
    }
}

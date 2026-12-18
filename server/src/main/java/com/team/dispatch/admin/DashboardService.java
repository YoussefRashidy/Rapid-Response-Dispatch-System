package com.team.dispatch.admin;

import com.team.dispatch.admin.DashboardDtos.FeedEvent;
import com.team.dispatch.admin.DashboardDtos.FeedResponse;
import com.team.dispatch.admin.DashboardDtos.LiveCounts;
import com.team.dispatch.admin.DashboardDtos.StatsResponse;
import com.team.dispatch.admin.DashboardDtos.Utilization;
import com.team.dispatch.common.ApiException;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;

import java.time.Duration;
import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.List;

@Service
public class DashboardService {

    private static final Duration DEFAULT_WINDOW = Duration.ofHours(24);
    private static final Duration MAX_WINDOW = Duration.ofDays(31);
    private static final int MAX_FEED_PAGE = 200;

    private final DashboardDao dashboardDao;

    public DashboardService(DashboardDao dashboardDao) {
        this.dashboardDao = dashboardDao;
    }

    /** Both limits are optional: the last 24 hours by default. */
    public StatsResponse getStats(Instant from, Instant to) {
        // The columns hold milliseconds, and an open mission cannot count time that has not happened yet
        Instant now = Instant.now().truncatedTo(ChronoUnit.MILLIS);
        Instant end = to == null || to.isAfter(now) ? now : to;
        Instant start = from == null ? end.minus(DEFAULT_WINDOW) : from;
        if (!start.isBefore(end)) {
            throw new ApiException(HttpStatus.BAD_REQUEST, "'from' must be before 'to' and in the past");
        }
        if (start.isBefore(end.minus(MAX_WINDOW))) {
            throw new ApiException(HttpStatus.BAD_REQUEST, "The time range cannot be longer than 31 days");
        }

        LiveCounts counts = dashboardDao.findLiveCounts();
        Double busyNow = counts.onDutyUnits() == 0 ? null : (double) counts.busyUnits() / counts.onDutyUnits();
        return new StatsResponse(
                start,
                end,
                counts,
                dashboardDao.findResponseTime(start, end),
                new Utilization(busyNow, dashboardDao.findUtilization(start, end)),
                dashboardDao.findIncidentsPerHour(start, end));
    }

    public FeedResponse getFeed(String before, int limit) {
        if (limit < 1 || limit > MAX_FEED_PAGE) {
            throw new ApiException(HttpStatus.BAD_REQUEST, "'limit' must be between 1 and " + MAX_FEED_PAGE);
        }
        FeedCursor cursor = before == null ? null : FeedCursor.decode(before);

        // One extra row tells whether another page exists
        List<FeedEvent> events = dashboardDao.findFeed(cursor, limit + 1);
        if (events.size() <= limit) {
            return new FeedResponse(events, null);
        }
        List<FeedEvent> page = events.subList(0, limit);
        return new FeedResponse(page, FeedCursor.after(page.getLast()).encode());
    }
}

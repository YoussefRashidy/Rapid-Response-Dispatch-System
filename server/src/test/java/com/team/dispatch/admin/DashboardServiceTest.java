package com.team.dispatch.admin;

import com.team.dispatch.admin.DashboardDtos.FeedEvent;
import com.team.dispatch.admin.DashboardDtos.FeedEventType;
import com.team.dispatch.admin.DashboardDtos.LiveCounts;
import com.team.dispatch.common.ApiException;
import org.junit.jupiter.api.Test;

import java.math.BigDecimal;
import java.time.Duration;
import java.time.Instant;
import java.util.List;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertNull;
import static org.junit.jupiter.api.Assertions.assertThrows;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

class DashboardServiceTest {

    private static final Instant AT = Instant.parse("2026-12-18T10:00:00.123Z");

    private final DashboardDao dao = mock(DashboardDao.class);
    private final DashboardService service = new DashboardService(dao);

    @Test
    void utilizationNowIsBusyOverOnDuty() {
        when(dao.findLiveCounts()).thenReturn(new LiveCounts(14, 3, 5, 14, 19));
        assertEquals(14.0 / 19, service.getStats(null, null).utilization().now());
    }

    @Test
    void utilizationNowIsNullWhenNobodyIsOnDuty() {
        when(dao.findLiveCounts()).thenReturn(new LiveCounts(0, 3, 0, 0, 0));
        assertNull(service.getStats(null, null).utilization().now());
    }

    @Test
    void windowDefaultsTo24HoursAndNeverEndsInTheFuture() {
        when(dao.findLiveCounts()).thenReturn(new LiveCounts(0, 0, 0, 0, 0));
        var stats = service.getStats(null, Instant.now().plusSeconds(3600));
        assertFalse(stats.to().isAfter(Instant.now()));
        assertEquals(Duration.ofHours(24), Duration.between(stats.from(), stats.to()));
    }

    @Test
    void cursorPointsAtTheLastEventOfTheFullPage() {
        when(dao.findFeed(any(), eq(3))).thenReturn(List.of(
                event(9, FeedEventType.RESOLVED), event(9, FeedEventType.ARRIVED), event(8, FeedEventType.REPORTED)));

        var page = service.getFeed(null, 2);

        assertEquals(2, page.events().size());
        assertEquals(new FeedCursor(AT, 9, FeedEventType.ARRIVED), FeedCursor.decode(page.nextCursor()));
    }

    @Test
    void lastPageHasNoCursor() {
        when(dao.findFeed(any(), eq(3))).thenReturn(List.of(event(9, FeedEventType.REPORTED)));
        assertNull(service.getFeed(null, 2).nextCursor());
    }

    @Test
    void badCursorsAreRejected() {
        for (String cursor : List.of("", "abc", "1-2", "1-2-9", "1-2--1", "1-2-3-4", "99999999999999999999-1-1")) {
            assertThrows(ApiException.class, () -> service.getFeed(cursor, 50), cursor);
        }
    }

    private static FeedEvent event(long incidentId, FeedEventType type) {
        return new FeedEvent(incidentId + "-" + type, type, AT, incidentId, 3, "pending",
                BigDecimal.ONE, BigDecimal.ONE, null);
    }
}

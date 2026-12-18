package com.team.dispatch.admin;

import com.team.dispatch.admin.DashboardDtos.FeedEvent;
import com.team.dispatch.admin.DashboardDtos.FeedEventType;
import com.team.dispatch.common.ApiException;
import org.springframework.http.HttpStatus;

import java.time.DateTimeException;
import java.time.Instant;

/**
 * Where a feed page ended. Time alone is not enough: several events can share a millisecond, so the
 * incident id and the event type complete the order and no event is skipped or repeated.
 */
public record FeedCursor(Instant at, long incidentId, FeedEventType type) {

    public static FeedCursor after(FeedEvent last) {
        return new FeedCursor(last.at(), last.incidentId(), last.type());
    }

    // Plain letters, digits and dashes, so it is safe in a URL
    public String encode() {
        return at.toEpochMilli() + "-" + incidentId + "-" + type.ordinal();
    }

    public static FeedCursor decode(String text) {
        try {
            String[] parts = text.split("-", -1);
            if (parts.length != 3) {
                throw new IllegalArgumentException("Expected three parts");
            }
            return new FeedCursor(
                    Instant.ofEpochMilli(Long.parseLong(parts[0])),
                    Long.parseLong(parts[1]),
                    FeedEventType.values()[Integer.parseInt(parts[2])]);
        } catch (IllegalArgumentException | ArrayIndexOutOfBoundsException | DateTimeException e) {
            throw new ApiException(HttpStatus.BAD_REQUEST, "Invalid feed cursor");
        }
    }
}

package com.team.dispatch.operator.dutySession;

import java.time.Instant;

public record DutySession(long sessionId, long operatorId, Instant sessionStartTime, Instant sessionEndTime) {
}

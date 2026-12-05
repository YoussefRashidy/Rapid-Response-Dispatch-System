package com.team.dispatch.operator;

public record Operator(long userId, Status status, String callsign, boolean pendingOffDuty) {
}

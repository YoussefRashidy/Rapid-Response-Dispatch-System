package com.team.dispatch.assignment;

/**
 * Values of the p_status OUT parameter of assign_next_incident.
 * Keep in sync with V3__procedures.sql.
 */
public final class AssignmentStatus {

    /** An incident was assigned and the transaction committed. */
    public static final String ASSIGNED = "ASSIGNED";

    /** There is no pending incident. */
    public static final String NO_PENDING_INCIDENT = "NO_PENDING_INCIDENT";

    /** No candidate operator could be locked. May be temporary. */
    public static final String NO_AVAILABLE_OPERATOR = "NO_AVAILABLE_OPERATOR";

    /** Other dispatchers hold the candidate incidents. Retry shortly. */
    public static final String CONTENTION_RETRY_EXCEEDED = "CONTENTION_RETRY_EXCEEDED";

    /** A unique constraint rejected the assignment (MySQL error 1062). */
    public static final String CONFLICT_1062 = "CONFLICT_1062";

    private AssignmentStatus() {
    }
}
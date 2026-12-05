package com.team.dispatch.admin;

import java.util.List;

public final class IntegrityCheckDtos {

    private IntegrityCheckDtos() {
    }

    public record DoubleAssignmentRow(
            long operatorId,
            int activeIncidentCount,
            String incidentIds
    ) {
    }

    public record BusyOperatorWithoutIncidentRow(
            long operatorId,
            String status
    ) {
    }

    public record ActiveIncidentWithNonBusyOperatorRow(
            long incidentId,
            String incidentStatus,
            long operatorId,
            String operatorStatus
    ) {
    }

    public record IntegrityCheckResponse(
            boolean healthy,
            List<DoubleAssignmentRow> doubleAssignments,
            List<BusyOperatorWithoutIncidentRow> busyOperatorsWithoutActiveIncident,
            List<ActiveIncidentWithNonBusyOperatorRow> activeIncidentsWithNonBusyOperator
    ) {
    }
}


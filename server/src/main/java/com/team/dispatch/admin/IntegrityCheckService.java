package com.team.dispatch.admin;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;

import static com.team.dispatch.admin.IntegrityCheckDtos.ActiveIncidentWithNonBusyOperatorRow;
import static com.team.dispatch.admin.IntegrityCheckDtos.BusyOperatorWithoutIncidentRow;
import static com.team.dispatch.admin.IntegrityCheckDtos.DoubleAssignmentRow;
import static com.team.dispatch.admin.IntegrityCheckDtos.IntegrityCheckResponse;

@Service
public class IntegrityCheckService {

    private final IntegrityCheckDao integrityCheckDao;

    public IntegrityCheckService(IntegrityCheckDao integrityCheckDao) {
        this.integrityCheckDao = integrityCheckDao;
    }

    // Single read-only transaction keeps all three checks on the same InnoDB snapshot.
    @Transactional(readOnly = true)
    public IntegrityCheckResponse runChecks() {
        List<DoubleAssignmentRow> doubles = integrityCheckDao.findDoubleAssignments();
        List<BusyOperatorWithoutIncidentRow> busyDrift = integrityCheckDao.findBusyOperatorsWithoutActiveIncident();
        List<ActiveIncidentWithNonBusyOperatorRow> activeDrift = integrityCheckDao.findActiveIncidentsWithNonBusyOperator();

        boolean healthy = doubles.isEmpty() && busyDrift.isEmpty() && activeDrift.isEmpty();
        return new IntegrityCheckResponse(healthy, doubles, busyDrift, activeDrift);
    }
}


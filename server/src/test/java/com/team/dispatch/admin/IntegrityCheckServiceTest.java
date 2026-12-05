package com.team.dispatch.admin;

import org.junit.jupiter.api.Test;
import org.mockito.Mockito;

import java.util.List;

import static com.team.dispatch.admin.IntegrityCheckDtos.ActiveIncidentWithNonBusyOperatorRow;
import static com.team.dispatch.admin.IntegrityCheckDtos.BusyOperatorWithoutIncidentRow;
import static com.team.dispatch.admin.IntegrityCheckDtos.DoubleAssignmentRow;
import static com.team.dispatch.admin.IntegrityCheckDtos.IntegrityCheckResponse;
import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertFalse;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.Mockito.when;

class IntegrityCheckServiceTest {

    @Test
    void returnsHealthyTrueWhenNoViolationsExist() {
        IntegrityCheckDao dao = Mockito.mock(IntegrityCheckDao.class);
        when(dao.findDoubleAssignments()).thenReturn(List.of());
        when(dao.findBusyOperatorsWithoutActiveIncident()).thenReturn(List.of());
        when(dao.findActiveIncidentsWithNonBusyOperator()).thenReturn(List.of());

        IntegrityCheckResponse result = new IntegrityCheckService(dao).runChecks();

        assertTrue(result.healthy());
        assertTrue(result.doubleAssignments().isEmpty());
        assertTrue(result.busyOperatorsWithoutActiveIncident().isEmpty());
        assertTrue(result.activeIncidentsWithNonBusyOperator().isEmpty());
    }

    @Test
    void returnsHealthyFalseWhenAnyViolationExists() {
        IntegrityCheckDao dao = Mockito.mock(IntegrityCheckDao.class);
        when(dao.findDoubleAssignments()).thenReturn(List.of(new DoubleAssignmentRow(7L, 2, "10,11")));
        when(dao.findBusyOperatorsWithoutActiveIncident()).thenReturn(List.of(new BusyOperatorWithoutIncidentRow(8L, "busy")));
        when(dao.findActiveIncidentsWithNonBusyOperator())
                .thenReturn(List.of(new ActiveIncidentWithNonBusyOperatorRow(12L, "assigned", 9L, "available")));

        IntegrityCheckResponse result = new IntegrityCheckService(dao).runChecks();

        assertFalse(result.healthy());
        assertEquals(1, result.doubleAssignments().size());
        assertEquals(1, result.busyOperatorsWithoutActiveIncident().size());
        assertEquals(1, result.activeIncidentsWithNonBusyOperator().size());
    }
}


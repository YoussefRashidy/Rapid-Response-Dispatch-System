package com.team.dispatch.incident;

import com.team.dispatch.common.ApiException;
import com.team.dispatch.incident.IncidentDtos.IncidentResponse;
import com.team.dispatch.incident.IncidentDtos.ReportIncidentRequest;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;

import java.util.ArrayList;
import java.util.List;
import java.util.Optional;

@Service
public class IncidentService {

    private final IncidentDao incidentDao;

    public IncidentService(IncidentDao incidentDao) {
        this.incidentDao = incidentDao;
    }

    public IncidentResponse report(long reporterId, ReportIncidentRequest request) {
        long incidentId;
        try {
            incidentId = incidentDao.insert(
                    reporterId,
                    request.severity(),
                    request.latitude(),
                    request.longitude(),
                    request.description().trim());
        } catch (DataIntegrityViolationException e) {
            // unknown severity, or a CHECK constraint failed
            throw new ApiException(HttpStatus.BAD_REQUEST, "Invalid incident data");
        }

        // The report is already saved and committed at this point.
        // TODO when the assignment owner's AssignmentService exists: try to dispatch now,
        // inside try/catch so a failed assignment can never break or undo the report:
        //   try { assignmentService.assignNext(); } catch (RuntimeException e) { log it }

        Optional<Incident> saved = incidentDao.findById(incidentId);
        if (saved.isEmpty()) {
            throw new IllegalStateException("Incident " + incidentId + " was saved but could not be read back");
        }
        return IncidentResponse.from(saved.get());
    }

    // Allowed for: the reporter, the operator assigned to it, or an admin
    public IncidentResponse getById(long incidentId, long userId, boolean isAdmin) {
        Optional<Incident> found = incidentDao.findById(incidentId);
        if (found.isEmpty()) {
            throw new ApiException(HttpStatus.NOT_FOUND, "Incident not found");
        }
        Incident incident = found.get();

        boolean isReporter = incident.reporterId() == userId;
        boolean isAssignedOperator = incident.operatorId() != null && incident.operatorId() == userId;

        if (!isAdmin && !isReporter && !isAssignedOperator) {
            throw new ApiException(HttpStatus.NOT_FOUND, "Incident not found");
        }
        return IncidentResponse.from(incident);
    }

    // The logged-in user's own reports, newest first
    public List<IncidentResponse> getMine(long userId) {
        List<IncidentResponse> result = new ArrayList<>();
        for (Incident incident : incidentDao.findByReporter(userId)) {
            result.add(IncidentResponse.from(incident));
        }
        return result;
    }
}
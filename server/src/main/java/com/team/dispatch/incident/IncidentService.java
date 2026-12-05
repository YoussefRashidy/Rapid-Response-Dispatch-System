package com.team.dispatch.incident;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import com.team.dispatch.assignment.AssignmentService;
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
    private final AssignmentService assignmentService;
    private static final Logger log = LoggerFactory.getLogger(IncidentService.class);


    public IncidentService(IncidentDao incidentDao, AssignmentService assignmentService) {
        this.incidentDao = incidentDao;
        this.assignmentService = assignmentService;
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
        try {
            assignmentService.triggerAssignment();
        } catch (RuntimeException e) {
            log.warn("Dispatch after report {} failed, will retry on the next trigger", incidentId, e);
        }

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
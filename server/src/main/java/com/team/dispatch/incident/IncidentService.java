package com.team.dispatch.incident;

import com.team.dispatch.assignment.AssignmentTrigger;
import com.team.dispatch.common.ApiException;
import com.team.dispatch.incident.IncidentDtos.IncidentResponse;
import com.team.dispatch.incident.IncidentDtos.ReportIncidentRequest;
import com.team.dispatch.realtime.LiveEvents.IncidentChanged;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;

@Service
public class IncidentService {
    private static final Logger log = LoggerFactory.getLogger(AssignmentTrigger.class);

    private final IncidentDao incidentDao;
    private final AssignmentTrigger assignmentTrigger;
    private final ApplicationEventPublisher events;

    public IncidentService(IncidentDao incidentDao, AssignmentTrigger assignmentTrigger,
                           ApplicationEventPublisher events) {
        this.incidentDao = incidentDao;
        this.assignmentTrigger = assignmentTrigger;
        this.events = events;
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

        events.publishEvent(new IncidentChanged(incidentId));

        // AssignmentTrigger's scheduled sweep picks up saved incidents about every two seconds.
        try{
            assignmentTrigger.fire();
        }catch(Exception e){
            log.warn(e.getMessage(), "couldn't assign incident");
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

    // The incident the operator is working on now, if any
    public Optional<IncidentResponse> getActiveMission(long operatorId) {
        return incidentDao.findActiveByOperator(operatorId).map(IncidentResponse::from);
    }

    // What the admin map shows: pending, assigned and arrived
    public List<IncidentResponse> getActive() {
        return incidentDao.findActive().stream().map(IncidentResponse::from).toList();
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

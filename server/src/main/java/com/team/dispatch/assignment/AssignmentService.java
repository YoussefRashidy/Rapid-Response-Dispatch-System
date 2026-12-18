package com.team.dispatch.assignment;

import com.team.dispatch.admin.SystemConfigDao;
import com.team.dispatch.realtime.LiveEvents.IncidentAssigned;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.stereotype.Service;

import java.util.List;

import static com.team.dispatch.assignment.AssignmentDtos.*;

@Service
public class AssignmentService {
    private static final String CANDIDATE_LIMIT_KEY = "candidate_limit";
    private static final int DEFAULT_MAX_CANDIDATES = 5;

    private final AssignmentDao assignmentDao;
    private final SystemConfigDao systemConfigDao;
    private final ApplicationEventPublisher events;

    public AssignmentService(AssignmentDao assignmentDao, SystemConfigDao systemConfigDao,
                             ApplicationEventPublisher events) {
        this.assignmentDao = assignmentDao;
        this.systemConfigDao = systemConfigDao;
        this.events = events;
    }

    public List<QueueItemResponse> getPendingQueue() {
        return assignmentDao.findPendingQueue();
    }

    /** Every assignment goes through here: a new report, the sweep, going on duty and resolving. */
    public AssignmentResult triggerAssignment() {
        AssignmentResult result = assignmentDao.assignNextItem(
                systemConfigDao.getInt(CANDIDATE_LIMIT_KEY, DEFAULT_MAX_CANDIDATES));
        if (AssignmentStatus.ASSIGNED.equals(result.status())) {
            events.publishEvent(new IncidentAssigned(result.incidentId(), result.operatorId()));
        }
        return result;
    }
}

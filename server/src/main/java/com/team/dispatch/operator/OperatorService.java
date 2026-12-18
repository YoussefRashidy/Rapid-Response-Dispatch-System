package com.team.dispatch.operator;

import com.team.dispatch.assignment.AssignmentDtos.AssignmentResult;
import com.team.dispatch.assignment.AssignmentService;
import com.team.dispatch.common.ApiException;
import com.team.dispatch.operator.OperatorDao.DutyOnResult;
import com.team.dispatch.operator.OperatorDao.IncidentTransitionResult;
import com.team.dispatch.operator.OperatorDao.LocationUpdateResult;
import com.team.dispatch.operator.OperatorDtos.ArriveResponse;
import com.team.dispatch.operator.OperatorDtos.DutyOffResponse;
import com.team.dispatch.operator.OperatorDtos.DutyOnResponse;
import com.team.dispatch.operator.OperatorDtos.LocationRequest;
import com.team.dispatch.operator.OperatorDtos.LocationResponse;
import com.team.dispatch.operator.OperatorDtos.MyOperatorResponse;
import com.team.dispatch.operator.OperatorDtos.OperatorResponse;
import com.team.dispatch.operator.OperatorDtos.PromoteOperatorRequest;
import com.team.dispatch.operator.OperatorDtos.ResolveResponse;
import com.team.dispatch.realtime.LiveEvents.IncidentChanged;
import com.team.dispatch.realtime.LiveEvents.OperatorChanged;
import com.team.dispatch.realtime.LiveEvents.OperatorMoved;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;

import java.time.Instant;
import java.time.LocalDate;
import java.time.ZoneId;
import java.util.List;
import java.util.Objects;

@Service
public class OperatorService {

    private static final Logger log = LoggerFactory.getLogger(OperatorService.class);

    // "Completed today" follows the operators' day, not the UTC day
    private static final ZoneId CITY_ZONE = ZoneId.of("Africa/Cairo");

    private final OperatorDao operatorDao;
    private final AssignmentService assignmentService;
    private final ApplicationEventPublisher events;

    public OperatorService(OperatorDao operatorDao, AssignmentService assignmentService,
                           ApplicationEventPublisher events) {
        this.operatorDao = operatorDao;
        this.assignmentService = assignmentService;
        this.events = events;
    }

    public OperatorResponse promoteToOperator(PromoteOperatorRequest request) {
        String status = operatorDao.promoteToOperator(request.userId(), request.callsign().trim());
        switch (String.valueOf(status)) {
            case "PROMOTED" -> {
                events.publishEvent(new OperatorChanged(request.userId()));
                return getOperatorProfile(request.userId());
            }
            case "USER_NOT_FOUND" ->
                    throw new ApiException(HttpStatus.NOT_FOUND, "User not found");
            case "NOT_A_CITIZEN" ->
                    throw new ApiException(HttpStatus.CONFLICT, "Only citizen users can be promoted to operator");
            case "DUPLICATE_CALLSIGN" ->
                    throw new ApiException(HttpStatus.CONFLICT, "Callsign is already in use");
            default ->
                    throw new IllegalStateException("Unexpected promote_to_operator status: " + status);
        }
    }

    public OperatorResponse getOperatorProfile(long operatorId) {
        return operatorDao.findProfileById(operatorId)
                .orElseThrow(() -> new ApiException(HttpStatus.NOT_FOUND, "Operator not found"));
    }

    public MyOperatorResponse getMyProfile(long operatorId) {
        Instant startOfToday = LocalDate.now(CITY_ZONE).atStartOfDay(CITY_ZONE).toInstant();
        return MyOperatorResponse.from(
                getOperatorProfile(operatorId),
                operatorDao.countResolvedSince(operatorId, startOfToday));
    }

    public List<OperatorResponse> getAllOperators() {
        return operatorDao.findAllProfiles();
    }

    public DutyOnResponse goOnDuty(long operatorId, LocationRequest request) {
        DutyOnResult result = operatorDao.goOnDuty(operatorId, request.latitude(), request.longitude());
        switch (String.valueOf(result.status())) {
            case "ON_DUTY" -> {
                events.publishEvent(new OperatorChanged(operatorId));
                Long assignedIncidentId = tryDispatchFor(operatorId);
                Status currentStatus = assignedIncidentId != null ? Status.BUSY : Status.AVAILABLE;
                return new DutyOnResponse(result.sessionId(), currentStatus, assignedIncidentId);
            }
            case "OPERATOR_NOT_FOUND" ->
                    throw new ApiException(HttpStatus.NOT_FOUND, "Operator not found");
            case "ALREADY_ON_DUTY" ->
                    throw new ApiException(HttpStatus.CONFLICT, "Operator is already on duty");
            case "OPEN_SESSION_EXISTS" ->
                    throw new ApiException(HttpStatus.CONFLICT, "Operator already has an open duty session");
            default ->
                    throw new IllegalStateException("Unexpected go_on_duty status: " + result.status());
        }
    }

    public DutyOffResponse goOffDuty(long operatorId) {
        String status = operatorDao.goOffDuty(operatorId);
        return switch (String.valueOf(status)) {
            case "OFF_DUTY" -> {
                events.publishEvent(new OperatorChanged(operatorId));
                yield new DutyOffResponse(Status.OFF_DUTY, false, "Operator is now off duty");
            }
            case "PENDING_OFF_DUTY" -> {
                events.publishEvent(new OperatorChanged(operatorId));
                yield new DutyOffResponse(Status.BUSY, true, "Operator will go off duty after resolving the current incident");
            }
            case "OPERATOR_NOT_FOUND" ->
                    throw new ApiException(HttpStatus.NOT_FOUND, "Operator not found");
            case "ALREADY_OFF_DUTY" ->
                    throw new ApiException(HttpStatus.CONFLICT, "Operator is already off duty");
            default ->
                    throw new IllegalStateException("Unexpected go_off_duty status: " + status);
        };
    }

    public LocationResponse updateLocation(long operatorId, LocationRequest request) {
        LocationUpdateResult result = operatorDao.updateLocation(operatorId, request.latitude(), request.longitude());
        return switch (String.valueOf(result.status())) {
            case "UPDATED" -> {
                events.publishEvent(new OperatorMoved(
                        operatorId, request.latitude(), request.longitude(), result.recordedAt()));
                yield new LocationResponse(request.latitude(), request.longitude(), result.recordedAt());
            }
            case "OPERATOR_NOT_FOUND" ->
                    throw new ApiException(HttpStatus.NOT_FOUND, "Operator not found");
            case "OPERATOR_OFF_DUTY" ->
                    throw new ApiException(HttpStatus.CONFLICT, "Cannot update location while off duty");
            default ->
                    throw new IllegalStateException("Unexpected update_location status: " + result.status());
        };
    }

    public ArriveResponse markArrived(long operatorId) {
        IncidentTransitionResult result = operatorDao.markArrived(operatorId);
        return switch (String.valueOf(result.status())) {
            case "ARRIVED" -> {
                events.publishEvent(new IncidentChanged(result.incidentId()));
                yield new ArriveResponse(result.incidentId(), "arrived", result.timestamp());
            }
            case "OPERATOR_NOT_FOUND" ->
                    throw new ApiException(HttpStatus.NOT_FOUND, "Operator not found");
            case "NO_ACTIVE_INCIDENT" ->
                    throw new ApiException(HttpStatus.CONFLICT, "Operator has no assigned incident to arrive at");
            case "ALREADY_ARRIVED" ->
                    throw new ApiException(HttpStatus.CONFLICT, "Operator has already arrived at this incident");
            default ->
                    throw new IllegalStateException("Unexpected mark_arrived status: " + result.status());
        };
    }

    public ResolveResponse markResolved(long operatorId) {
        IncidentTransitionResult result = operatorDao.markResolved(operatorId);
        return switch (String.valueOf(result.status())) {
            case "RESOLVED_OFF_DUTY" -> {
                publishResolved(result.incidentId(), operatorId);
                yield new ResolveResponse(result.incidentId(), result.timestamp(), Status.OFF_DUTY, true, null);
            }
            case "RESOLVED_AVAILABLE" -> {
                publishResolved(result.incidentId(), operatorId);
                Long nextIncidentId = tryDispatchFor(operatorId);
                Status currentStatus = nextIncidentId != null ? Status.BUSY : Status.AVAILABLE;
                yield new ResolveResponse(result.incidentId(), result.timestamp(), currentStatus, false, nextIncidentId);
            }
            case "OPERATOR_NOT_FOUND" ->
                    throw new ApiException(HttpStatus.NOT_FOUND, "Operator not found");
            case "NO_ACTIVE_INCIDENT" ->
                    throw new ApiException(HttpStatus.CONFLICT, "Operator has no active incident to resolve");
            case "NOT_ARRIVED_YET" ->
                    throw new ApiException(HttpStatus.CONFLICT, "Incident must be marked arrived before resolving");
            default ->
                    throw new IllegalStateException("Unexpected mark_resolved status: " + result.status());
        };
    }

    private void publishResolved(long incidentId, long operatorId) {
        events.publishEvent(new IncidentChanged(incidentId));
        events.publishEvent(new OperatorChanged(operatorId));
    }

    private Long tryDispatchFor(long operatorId) {
        try {
            AssignmentResult assignment = assignmentService.triggerAssignment();
            if (assignment != null
                    && assignment.incidentId() != null
                    && Objects.equals(assignment.operatorId(), operatorId)) {
                return assignment.incidentId();
            }
        } catch (RuntimeException e) {
            log.warn("Best-effort dispatch after operator {} state change failed: {}", operatorId, e.getMessage());
        }
        return null;
    }
}
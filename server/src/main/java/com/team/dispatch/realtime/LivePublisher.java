package com.team.dispatch.realtime;

import com.team.dispatch.admin.DashboardService;
import com.team.dispatch.incident.Incident;
import com.team.dispatch.incident.IncidentDao;
import com.team.dispatch.incident.IncidentDao.ActiveMission;
import com.team.dispatch.incident.IncidentDtos.IncidentResponse;
import com.team.dispatch.operator.OperatorDao;
import com.team.dispatch.realtime.LiveEvents.IncidentAssigned;
import com.team.dispatch.realtime.LiveEvents.IncidentChanged;
import com.team.dispatch.realtime.LiveEvents.OperatorChanged;
import com.team.dispatch.realtime.LiveEvents.OperatorMoved;
import jakarta.annotation.PreDestroy;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.transaction.event.TransactionalEventListener;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.HashMap;
import java.util.Map;
import java.util.Objects;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;

/**
 * Sends every change to the clients that may see it. The request that made the change does not wait for this,
 * and a failure here never reaches it.
 *
 * <p>The stored procedures commit before they return, so events are already published after the commit.
 * TransactionalEventListener keeps that true if a service method becomes transactional later.
 */
@Component
public class LivePublisher {

    private static final Logger log = LoggerFactory.getLogger(LivePublisher.class);

    /** What the citizen gets while a unit is on the way. */
    record MissionLocation(long incidentId, long operatorId, BigDecimal latitude, BigDecimal longitude,
                           Instant recordedAt) {
    }

    private final LiveConnections connections;
    private final IncidentDao incidentDao;
    private final OperatorDao operatorDao;
    private final DashboardService dashboardService;

    // The newest position of each unit since the last batch
    private final Map<Long, OperatorMoved> moved = new ConcurrentHashMap<>();

    // One thread on purpose: each message holds the state read at that moment, so with a single reader an
    // older state can never be sent after a newer one
    private final ThreadPoolExecutor executor = new ThreadPoolExecutor(
            1, 1, 0, TimeUnit.SECONDS, new LinkedBlockingQueue<>(),
            Thread.ofPlatform().name("live-publisher").factory(),
            new ThreadPoolExecutor.DiscardPolicy()); // only happens during shutdown

    public LivePublisher(LiveConnections connections, IncidentDao incidentDao, OperatorDao operatorDao,
                         DashboardService dashboardService) {
        this.connections = connections;
        this.incidentDao = incidentDao;
        this.operatorDao = operatorDao;
        this.dashboardService = dashboardService;
    }

    @TransactionalEventListener(fallbackExecution = true)
    public void on(IncidentChanged event) {
        inOrder(() -> incidentDao.findById(event.incidentId()).ifPresent(this::sendIncident));
    }

    @TransactionalEventListener(fallbackExecution = true)
    public void on(IncidentAssigned event) {
        inOrder(() -> {
            incidentDao.findById(event.incidentId()).ifPresent(incident -> {
                // A fast operator may already have finished it
                if ("assigned".equals(incident.status())
                        && Objects.equals(incident.operatorId(), event.operatorId())) {
                    connections.sendToUser(event.operatorId(), "mission.assigned", IncidentResponse.from(incident));
                }
                sendIncident(incident);
            });
            sendOperator(event.operatorId());
        });
    }

    @TransactionalEventListener(fallbackExecution = true)
    public void on(OperatorChanged event) {
        inOrder(() -> sendOperator(event.operatorId()));
    }

    @TransactionalEventListener(fallbackExecution = true)
    public void on(OperatorMoved event) {
        if (!connections.isEmpty()) {
            moved.merge(event.operatorId(), event,
                    (a, b) -> b.recordedAt().isBefore(a.recordedAt()) ? a : b);
        }
    }

    /** Batched, because hundreds of units send about 200 positions per second in total. */
    @Scheduled(fixedRate = 1000)
    void sendLocations() {
        Map<Long, OperatorMoved> batch = new HashMap<>();
        for (Long operatorId : moved.keySet()) {
            OperatorMoved position = moved.remove(operatorId);
            if (position != null) {
                batch.put(operatorId, position);
            }
        }
        if (batch.isEmpty()) {
            return;
        }
        connections.sendToAdmins("locations", batch.values());

        for (ActiveMission mission : incidentDao.findActiveMissions(batch.keySet())) {
            OperatorMoved position = batch.get(mission.operatorId());
            connections.sendToUser(mission.reporterId(), "operator.location", new MissionLocation(
                    mission.incidentId(), position.operatorId(), position.latitude(), position.longitude(),
                    position.recordedAt()));
        }
    }

    @Scheduled(fixedRate = 5000)
    void sendStats() {
        if (connections.hasAdmins()) {
            connections.sendToAdmins("stats", dashboardService.getStats(null, null));
        }
    }

    private void sendIncident(Incident incident) {
        IncidentResponse data = IncidentResponse.from(incident);
        connections.sendToUser(incident.reporterId(), "incident.updated", data);
        connections.sendToAdmins("incident.updated", data);
    }

    private void sendOperator(long operatorId) {
        if (connections.hasAdmins()) {
            operatorDao.findProfileById(operatorId)
                    .ifPresent(operator -> connections.sendToAdmins("operator.updated", operator));
        }
    }

    private void inOrder(Runnable task) {
        if (connections.isEmpty()) {
            return; // nobody is listening
        }
        executor.execute(() -> {
            try {
                task.run();
            } catch (RuntimeException e) {
                log.warn("A live message was not sent: {}", e.getMessage());
            }
        });
    }

    @PreDestroy
    void shutdown() {
        executor.shutdownNow();
    }
}

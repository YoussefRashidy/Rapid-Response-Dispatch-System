package com.team.dispatch.realtime;

import com.team.dispatch.admin.DashboardService;
import com.team.dispatch.auth.JwtService;
import com.team.dispatch.incident.Incident;
import com.team.dispatch.incident.IncidentDao;
import com.team.dispatch.incident.IncidentDao.ActiveMission;
import com.team.dispatch.operator.OperatorDao;
import com.team.dispatch.realtime.LiveEvents.IncidentAssigned;
import com.team.dispatch.realtime.LiveEvents.OperatorMoved;
import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.web.socket.CloseStatus;
import org.springframework.web.socket.PingMessage;
import org.springframework.web.socket.PongMessage;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketMessage;
import org.springframework.web.socket.WebSocketSession;
import tools.jackson.databind.json.JsonMapper;

import java.math.BigDecimal;
import java.time.Duration;
import java.time.Instant;
import java.util.List;
import java.util.Optional;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.CountDownLatch;

import static org.junit.jupiter.api.Assertions.assertEquals;
import static org.junit.jupiter.api.Assertions.assertTimeoutPreemptively;
import static org.junit.jupiter.api.Assertions.assertTrue;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyCollection;
import static org.mockito.Mockito.after;
import static org.mockito.Mockito.doAnswer;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.timeout;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

class LiveSocketTest {

    private static final long ADMIN = 1, OPERATOR = 2, CITIZEN = 3, OTHER_CITIZEN = 4;
    private static final BigDecimal LAT = new BigDecimal("31.200000"), LNG = new BigDecimal("29.910000");
    private static final int WAIT_MS = 2000;

    private final JsonMapper json = JsonMapper.builder().build();
    private final JwtService jwt = new JwtService("test-only-secret-key-with-at-least-32-bytes", 1);
    private final LiveConnections connections = new LiveConnections(json);
    private final LiveSocketHandler handler = new LiveSocketHandler(
            connections, jwt, json, Duration.ofSeconds(10), Duration.ofSeconds(20));
    private final IncidentDao incidentDao = mock(IncidentDao.class);
    private final LivePublisher publisher = new LivePublisher(
            connections, incidentDao, mock(OperatorDao.class), mock(DashboardService.class));

    @AfterEach
    void stop() {
        publisher.shutdown();
    }

    /** A fake client that records what it received. */
    private class Client {
        final WebSocketSession session = mock(WebSocketSession.class);
        final List<String> types = new CopyOnWriteArrayList<>();

        Client(String id) throws Exception {
            when(session.getId()).thenReturn(id);
            doAnswer(call -> {
                WebSocketMessage<?> message = call.getArgument(0);
                types.add(message instanceof TextMessage text
                        ? json.readTree(text.getPayload()).get("type").asString() : "ping");
                return null;
            }).when(session).sendMessage(any());
            handler.afterConnectionEstablished(session);
        }

        Client signIn(long userId, String role) throws Exception {
            say("{\"type\":\"auth\",\"token\":\"" + jwt.generateToken(userId, role) + "\"}");
            return this;
        }

        void say(String text) throws Exception {
            handler.handleMessage(session, new TextMessage(text));
        }

        void expect(String... expected) throws Exception {
            for (int waited = 0; types.size() < expected.length && waited < WAIT_MS; waited += 10) {
                Thread.sleep(10);
            }
            assertEquals(List.of(expected), types);
        }
    }

    @Test
    void anythingButAValidTokenClosesTheConnection() throws Exception {
        String good = jwt.generateToken(CITIZEN, "citizen");
        for (String first : List.of("hello", "null", "{\"type\":\"auth\"}", "{\"type\":\"auth\",\"token\":\"x\"}",
                "{\"type\":\"other\",\"token\":\"" + good + "\"}")) {
            Client client = new Client(first);
            client.say(first);
            verify(client.session, timeout(WAIT_MS)).close(LiveSocketHandler.INVALID_TOKEN);
            assertEquals(List.of(), client.types);
        }
        assertTrue(connections.isEmpty());
    }

    @Test
    void closesSilentExpiredAndDeadConnections() throws Exception {
        Instant now = Instant.now();
        Client silent = new Client("silent");
        Client dead = new Client("dead").signIn(CITIZEN, "citizen");
        dead.expect("ready");

        handler.checkConnections(now.plusSeconds(5));
        verify(silent.session, after(100).never()).close(any());

        handler.checkConnections(now.plusSeconds(21));
        verify(silent.session, timeout(WAIT_MS)).close(LiveSocketHandler.AUTH_TIMEOUT);
        verify(dead.session, timeout(WAIT_MS)).sendMessage(any(PingMessage.class));
        verify(dead.session, never()).close(any());

        handler.checkConnections(now.plusSeconds(60));
        verify(dead.session, timeout(WAIT_MS)).close(LiveSocketHandler.NO_ANSWER);

        Client expired = new Client("expired").signIn(CITIZEN, "citizen");
        handler.checkConnections(now.plusSeconds(3700));
        verify(expired.session, timeout(WAIT_MS)).close(LiveSocketHandler.INVALID_TOKEN);
    }

    @Test
    void anAnswerToThePingKeepsTheConnection() throws Exception {
        Client client = new Client("alive").signIn(CITIZEN, "citizen");
        handler.handleMessage(client.session, new PongMessage());
        handler.checkConnections(Instant.now().plusSeconds(45));
        verify(client.session, after(100).never()).close(any());
    }

    @Test
    void aBlockedClientDelaysNobodyAndIsDisconnected() throws Exception {
        CountDownLatch neverReads = new CountDownLatch(1);
        Client blocked = new Client("blocked");
        doAnswer(call -> {
            neverReads.await();
            return null;
        }).when(blocked.session).sendMessage(any());
        blocked.signIn(ADMIN, "admin");
        Client healthy = new Client("healthy").signIn(ADMIN, "admin");

        assertTimeoutPreemptively(Duration.ofSeconds(5), () -> {
            for (int i = 0; i < LiveConnection.MAX_WAITING_MESSAGES + 5; i++) {
                connections.sendToAdmins("stats", i);
                // the healthy client keeps up, so its own queue never fills
                while (healthy.types.size() < i + 2) {
                    Thread.sleep(1);
                }
            }
        });
        verify(blocked.session, timeout(WAIT_MS)).close(CloseStatus.SESSION_NOT_RELIABLE);
        verify(healthy.session, never()).close(any());
        neverReads.countDown();
    }

    @Test
    void messagesReachOnlyThePeopleInvolved() throws Exception {
        Client admin = new Client("admin").signIn(ADMIN, "admin");
        Client operator = new Client("operator").signIn(OPERATOR, "operator");
        Client phone = new Client("phone").signIn(CITIZEN, "citizen");
        Client tablet = new Client("tablet").signIn(CITIZEN, "citizen");
        Client other = new Client("other").signIn(OTHER_CITIZEN, "citizen");
        when(incidentDao.findById(42)).thenReturn(Optional.of(incident("assigned")));
        when(incidentDao.findActiveMissions(anyCollection()))
                .thenReturn(List.of(new ActiveMission(OPERATOR, 42, CITIZEN)));

        publisher.on(new IncidentAssigned(42, OPERATOR));
        admin.expect("ready", "incident.updated");
        publisher.on(new OperatorMoved(OPERATOR, LAT, LNG, Instant.now()));
        publisher.sendLocations();

        admin.expect("ready", "incident.updated", "locations");
        operator.expect("ready", "mission.assigned");
        phone.expect("ready", "incident.updated", "operator.location");
        tablet.expect("ready", "incident.updated", "operator.location");
        other.expect("ready");
    }

    @Test
    void aFinishedMissionIsNotAnnounced() throws Exception {
        Client operator = new Client("operator").signIn(OPERATOR, "operator");
        Client citizen = new Client("citizen").signIn(CITIZEN, "citizen");
        when(incidentDao.findById(42)).thenReturn(Optional.of(incident("resolved")));

        publisher.on(new IncidentAssigned(42, OPERATOR));

        citizen.expect("ready", "incident.updated");
        operator.expect("ready");
    }

    private static Incident incident(String status) {
        Instant at = Instant.parse("2026-12-18T10:00:00Z");
        return new Incident(42, CITIZEN, OPERATOR, 5, LAT, LNG, "Collision", status, at, at, null, null, null);
    }
}

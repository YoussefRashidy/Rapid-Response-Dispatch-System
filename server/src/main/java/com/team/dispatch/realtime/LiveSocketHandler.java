package com.team.dispatch.realtime;

import com.team.dispatch.auth.JwtService;
import com.team.dispatch.auth.JwtService.TokenUser;
import com.team.dispatch.auth.Role;
import io.jsonwebtoken.JwtException;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;
import org.springframework.web.socket.CloseStatus;
import org.springframework.web.socket.PingMessage;
import org.springframework.web.socket.PongMessage;
import org.springframework.web.socket.TextMessage;
import org.springframework.web.socket.WebSocketSession;
import org.springframework.web.socket.handler.TextWebSocketHandler;
import tools.jackson.core.JacksonException;
import tools.jackson.databind.json.JsonMapper;

import java.time.Duration;
import java.time.Instant;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;

/**
 * The /ws endpoint. The client sends {"type": "auth", "token": "..."} first and only listens after that.
 * The messages are described in docs/realtime_messages.md.
 */
@Component
public class LiveSocketHandler extends TextWebSocketHandler {

    /** The client must log in again before reconnecting. */
    static final CloseStatus INVALID_TOKEN = new CloseStatus(4401, "Missing, invalid or expired token");
    static final CloseStatus AUTH_TIMEOUT = new CloseStatus(4408, "No token received in time");
    static final CloseStatus NO_ANSWER = new CloseStatus(4409, "No answer to ping");

    record ReadyData(long userId, Role role) {
    }

    private record AuthMessage(String type, String token) {
    }

    private final Map<String, LiveConnection> bySession = new ConcurrentHashMap<>();
    private final LiveConnections connections;
    private final JwtService jwtService;
    private final JsonMapper json;
    private final Duration authTimeout;
    private final Duration pingInterval;

    public LiveSocketHandler(LiveConnections connections, JwtService jwtService, JsonMapper json,
                             @Value("${app.realtime.auth-timeout:10s}") Duration authTimeout,
                             @Value("${app.realtime.ping-interval:20s}") Duration pingInterval) {
        this.connections = connections;
        this.jwtService = jwtService;
        this.json = json;
        this.authTimeout = authTimeout;
        this.pingInterval = pingInterval;
    }

    @Override
    public void afterConnectionEstablished(WebSocketSession session) {
        bySession.put(session.getId(), new LiveConnection(session, Instant.now()));
    }

    @Override
    protected void handleTextMessage(WebSocketSession session, TextMessage message) {
        LiveConnection connection = bySession.get(session.getId());
        if (connection == null || connection.isClosed()) {
            return;
        }
        connection.seen(Instant.now());
        if (connection.user() != null) {
            return; // actions and locations go over REST
        }
        try {
            signIn(connection, message.getPayload());
        } catch (JwtException | IllegalArgumentException | JacksonException e) {
            connection.close(INVALID_TOKEN);
        }
    }

    private void signIn(LiveConnection connection, String payload) {
        AuthMessage auth = json.readValue(payload, AuthMessage.class);
        if (auth == null || !"auth".equals(auth.type()) || auth.token() == null) {
            throw new IllegalArgumentException("The first message must be the token");
        }
        TokenUser user = jwtService.readUser(auth.token());
        connection.accept(user);
        // "ready" is first in the queue, but leaves only once the connection is listed. Otherwise a change
        // between the two would be missed both here and in what the client loads after "ready"
        connection.send(connections.message("ready", new ReadyData(user.id(), user.role())));
        connections.add(connection);
        connection.startSending();
    }

    @Override
    protected void handlePongMessage(WebSocketSession session, PongMessage message) {
        LiveConnection connection = bySession.get(session.getId());
        if (connection != null) {
            connection.seen(Instant.now());
        }
    }

    @Override
    public void handleTransportError(WebSocketSession session, Throwable exception) {
        forget(session); // a dropped connection is normal on phones, so it is not logged
    }

    @Override
    public void afterConnectionClosed(WebSocketSession session, CloseStatus status) {
        forget(session);
    }

    private void forget(WebSocketSession session) {
        LiveConnection connection = bySession.remove(session.getId());
        if (connection != null) {
            connection.ended();
            connections.remove(connection);
        }
    }

    @Scheduled(fixedDelay = 1000)
    void checkConnections() {
        checkConnections(Instant.now());
    }

    /** Closes connections that did not send a token, stopped answering or whose token expired. Pings the rest. */
    void checkConnections(Instant now) {
        for (LiveConnection connection : bySession.values()) {
            TokenUser user = connection.user();
            if (connection.isClosed()) {
                connections.remove(connection);
            } else if (user == null) {
                if (now.isAfter(connection.openedAt().plus(authTimeout))) {
                    connection.close(AUTH_TIMEOUT);
                }
            } else if (now.isAfter(user.expiresAt())) {
                connection.close(INVALID_TOKEN);
            } else if (now.isAfter(connection.lastSeenAt().plus(pingInterval.multipliedBy(5).dividedBy(2)))) {
                connection.close(NO_ANSWER); // missed two pings
            } else if (!now.isBefore(connection.lastPingAt().plus(pingInterval))) {
                connection.pinged(now);
                connection.send(new PingMessage());
            }
        }
    }
}

package com.team.dispatch.realtime;

import com.team.dispatch.auth.Role;
import org.springframework.stereotype.Component;
import org.springframework.web.socket.TextMessage;
import tools.jackson.databind.json.JsonMapper;

import java.time.Instant;
import java.time.temporal.ChronoUnit;
import java.util.Map;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;

/** The signed-in connections. A user can have several, for example two dashboard tabs. */
@Component
public class LiveConnections {

    /** The shape of every message from the server. */
    record LiveMessage(String type, Instant at, Object data) {
    }

    private final Map<Long, Set<LiveConnection>> byUser = new ConcurrentHashMap<>();
    private final Set<LiveConnection> admins = ConcurrentHashMap.newKeySet();
    private final JsonMapper json;

    public LiveConnections(JsonMapper json) {
        this.json = json;
    }

    void add(LiveConnection connection) {
        byUser.compute(connection.user().id(), (id, connections) -> {
            Set<LiveConnection> result = connections == null ? ConcurrentHashMap.newKeySet() : connections;
            result.add(connection);
            return result;
        });
        if (connection.user().role() == Role.ADMIN) {
            admins.add(connection);
        }
    }

    void remove(LiveConnection connection) {
        if (connection.user() == null) {
            return;
        }
        admins.remove(connection);
        byUser.computeIfPresent(connection.user().id(), (id, connections) -> {
            connections.remove(connection);
            return connections.isEmpty() ? null : connections;
        });
    }

    boolean hasAdmins() {
        return !admins.isEmpty();
    }

    boolean isEmpty() {
        return byUser.isEmpty();
    }

    void sendToUser(long userId, String type, Object data) {
        send(byUser.getOrDefault(userId, Set.of()), type, data);
    }

    void sendToAdmins(String type, Object data) {
        send(admins, type, data);
    }

    TextMessage message(String type, Object data) {
        Instant now = Instant.now().truncatedTo(ChronoUnit.MILLIS);
        return new TextMessage(json.writeValueAsString(new LiveMessage(type, now, data)));
    }

    private void send(Set<LiveConnection> connections, String type, Object data) {
        if (connections.isEmpty()) {
            return;
        }
        TextMessage message = message(type, data); // written once, however many receive it
        connections.forEach(connection -> connection.send(message));
    }
}

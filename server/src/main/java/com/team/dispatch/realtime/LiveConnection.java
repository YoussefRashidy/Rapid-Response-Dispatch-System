package com.team.dispatch.realtime;

import com.team.dispatch.auth.JwtService.TokenUser;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.web.socket.CloseStatus;
import org.springframework.web.socket.WebSocketMessage;
import org.springframework.web.socket.WebSocketSession;

import java.io.IOException;
import java.time.Instant;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * One client connection. Messages wait in a short queue that the connection's own thread sends, so a slow
 * client only delays itself. When its queue is full it is disconnected, and it reloads over REST.
 */
class LiveConnection {

    static final int MAX_WAITING_MESSAGES = 200;

    private static final Logger log = LoggerFactory.getLogger(LiveConnection.class);

    private final WebSocketSession session;
    private final Instant openedAt;
    private final BlockingQueue<WebSocketMessage<?>> waiting = new LinkedBlockingQueue<>(MAX_WAITING_MESSAGES);
    private final AtomicBoolean closed = new AtomicBoolean();

    private volatile TokenUser user; // null until the token is accepted
    private volatile Instant lastSeenAt;
    private volatile Instant lastPingAt;
    private volatile Thread sender;

    LiveConnection(WebSocketSession session, Instant now) {
        this.session = session;
        this.openedAt = now;
        this.lastSeenAt = now;
        this.lastPingAt = now;
    }

    TokenUser user() {
        return user;
    }

    void accept(TokenUser user) {
        this.user = user;
    }

    Instant openedAt() {
        return openedAt;
    }

    Instant lastSeenAt() {
        return lastSeenAt;
    }

    void seen(Instant now) {
        lastSeenAt = now;
    }

    Instant lastPingAt() {
        return lastPingAt;
    }

    void pinged(Instant now) {
        lastPingAt = now;
    }

    boolean isClosed() {
        return closed.get();
    }

    /** Returns immediately. */
    void send(WebSocketMessage<?> message) {
        if (!closed.get() && !waiting.offer(message)) {
            log.warn("Disconnecting user {}: {} messages are waiting", user.id(), MAX_WAITING_MESSAGES);
            close(CloseStatus.SESSION_NOT_RELIABLE);
        }
    }

    void startSending() {
        sender = Thread.ofVirtual().name("ws-" + session.getId()).start(() -> {
            try {
                while (!closed.get()) {
                    session.sendMessage(waiting.take());
                }
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
            } catch (IOException | RuntimeException e) {
                close(CloseStatus.SESSION_NOT_RELIABLE); // the client is gone
            }
        });
    }

    /** Returns immediately: closing can wait for a message that is stuck on its way to the client. */
    void close(CloseStatus status) {
        if (!closed.compareAndSet(false, true)) {
            return;
        }
        Thread.startVirtualThread(() -> {
            try {
                session.close(status);
            } catch (IOException | RuntimeException e) {
                log.debug("Closing {} failed: {}", session.getId(), e.getMessage());
            } finally {
                stopSending();
            }
        });
    }

    /** The connection has ended. */
    void ended() {
        closed.set(true);
        stopSending();
    }

    private void stopSending() {
        Thread current = sender;
        if (current != null) {
            current.interrupt();
        }
    }
}

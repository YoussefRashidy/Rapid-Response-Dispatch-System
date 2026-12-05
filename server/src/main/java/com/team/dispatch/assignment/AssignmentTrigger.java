package com.team.dispatch.assignment;

import jakarta.annotation.PreDestroy;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.dao.PessimisticLockingFailureException;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Component;

import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.ThreadLocalRandom;
import java.util.concurrent.ThreadPoolExecutor;
import java.util.concurrent.TimeUnit;

@Component
public class AssignmentTrigger {

    private static final Logger log = LoggerFactory.getLogger(AssignmentTrigger.class);

    private static final int WORKERS = 4;
    private static final int MAX_RETRIES = 5;

    private final AssignmentService assignmentService;

    // At most WORKERS runs execute and WORKERS more wait; extra triggers are dropped.
    private final ExecutorService executor = new ThreadPoolExecutor(
            WORKERS, WORKERS, 0, TimeUnit.SECONDS,
            new ArrayBlockingQueue<>(WORKERS),
            new ThreadPoolExecutor.DiscardPolicy());

    public AssignmentTrigger(AssignmentService assignmentService) {
        this.assignmentService = assignmentService;
    }

    /** Asks for a dispatch run and returns immediately. */
    public void fire() {
        executor.execute(this::drain);
    }

    /** Catches anything a trigger missed. */
    @Scheduled(fixedDelay = 2000)
    public void sweep() {
        fire();
    }

    /** Assigns incidents until nothing more can be done or retries run out. */
    private void drain() {
        try {
            int retries = 0;
            while (retries < MAX_RETRIES) {
                try {
                    var assignmentResult = assignmentService.triggerAssignment() ;
                    switch (assignmentResult.status()) {
                        case AssignmentStatus.ASSIGNED -> {
                            retries = 0;
                            // TODO: push the assignment over WebSocket
                        }
                        case AssignmentStatus.CONTENTION_RETRY_EXCEEDED,
                             AssignmentStatus.CONFLICT_1062 -> {
                            retries++;
                            backOff();
                        }
                        default -> {
                            return; // no pending incident or no available operator
                        }
                    }
                } catch (PessimisticLockingFailureException e) {
                    retries++; // deadlock or lock wait timeout
                    backOff();
                }
            }
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        } catch (RuntimeException e) {
            log.error("Dispatch failed", e);
        }
    }

    /** Random pause so that colliding workers do not retry together. */
    private void backOff() throws InterruptedException {
        Thread.sleep(ThreadLocalRandom.current().nextInt(20, 100));
    }

    @PreDestroy
    void shutdown() {
        executor.shutdown();
    }
}
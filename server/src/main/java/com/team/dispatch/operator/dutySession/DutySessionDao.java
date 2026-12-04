package com.team.dispatch.operator.dutySession;

import org.springframework.jdbc.core.RowMapper;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.jdbc.support.GeneratedKeyHolder;
import org.springframework.jdbc.support.KeyHolder;
import org.springframework.stereotype.Repository;

import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Timestamp;
import java.time.Instant;
import java.util.List;
import java.util.Objects;
import java.util.Optional;

@Repository
public class DutySessionDao {
    private final JdbcClient jdbcClient;
    private final DutySessionRowMapper dutySessionRowMapper = new DutySessionRowMapper();

    public DutySessionDao(JdbcClient jdbcClient) {
        this.jdbcClient = jdbcClient;
    }

    private static class DutySessionRowMapper implements RowMapper<DutySession> {
        public DutySession mapRow(ResultSet rs, int rowNum) throws SQLException {
            long sessionId = rs.getLong("id");
            long operatorId = rs.getLong("operator_id");
            Instant sessionStartTime = rs.getTimestamp("started_at").toInstant();
            Timestamp endedTs = rs.getTimestamp("ended_at");
            Instant sessionEndTime = endedTs != null ? endedTs.toInstant() : null;

            return new DutySession(sessionId, operatorId, sessionStartTime, sessionEndTime);
        }
    }


    public Long startDutySession(Long operatorId) {

        KeyHolder keyHolder = new GeneratedKeyHolder();
        jdbcClient.sql("""
                        INSERT INTO duty_sessions (operator_id , started_at)
                        VALUES (:operator_id, :started_at)
                        """)
                .param("operator_id", operatorId)
                .param("started_at", Instant.now())
                .update(keyHolder);
        return Objects.requireNonNull(keyHolder.getKey(), "Generated ID was null").longValue();
    }

    public List<DutySession> findDutySessionsByOperatorId(Long operatorId) {
        return jdbcClient.sql("""
                        SELECT *
                        FROM duty_sessions
                        WHERE operator_id = :operatorId
                        ORDER BY id
                        """)
                .param("operatorId", operatorId)
                .query(dutySessionRowMapper)
                .list();
    }

    public List<DutySession> findAllDutySessions() {
        return jdbcClient.sql("""
                        SELECT *
                        FROM duty_sessions
                        ORDER BY operator_id
                        """)
                .query(dutySessionRowMapper)
                .list();
    }

    public Optional<DutySession> findActiveDutySessionByOperatorId(Long operatorId) {
        return jdbcClient.sql("""
                        SELECT *
                        FROM duty_sessions
                        WHERE operator_id = :operatorId
                          AND ended_at IS NULL
                        ORDER BY started_at DESC
                        LIMIT 1
                        """)
                .param("operatorId", operatorId)
                .query(dutySessionRowMapper)
                .optional();
    }

    public boolean endDutySession(Long id) {
        int affectedRows = jdbcClient.sql("""
                            UPDATE duty_sessions
                            SET ended_at = :endedAt
                            WHERE id = :id
                              AND ended_at IS NULL
                        """)
                .param("endedAt", Instant.now())
                .param("id", id)
                .update();
        return affectedRows > 0;
    }
}

package com.team.dispatch.operator;

import com.team.dispatch.common.DbTime;
import com.team.dispatch.operator.OperatorDtos.OperatorResponse;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.RowMapper;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

import java.math.BigDecimal;
import java.sql.CallableStatement;
import java.sql.Types;
import java.time.Instant;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.util.List;
import java.util.Optional;

@Repository
public class OperatorDao {

    private final JdbcClient jdbcClient;
    private final JdbcTemplate jdbcTemplate;

    private final RowMapper<Operator> operatorRowMapper = (rs, rowNum) -> new Operator(
            rs.getLong("user_id"),
            Status.fromDb(rs.getString("status")),
            rs.getString("callsign"),
            rs.getBoolean("pending_off_duty")
    );

    private final RowMapper<OperatorResponse> profileRowMapper = (rs, rowNum) -> new OperatorResponse(
            rs.getLong("user_id"),
            rs.getString("callsign"),
            Status.fromDb(rs.getString("status")),
            rs.getBoolean("pending_off_duty"),
            rs.getBigDecimal("latitude"),
            rs.getBigDecimal("longitude"),
            DbTime.read(rs, "recorded_at")
    );

    public OperatorDao(JdbcClient jdbcClient, JdbcTemplate jdbcTemplate) {
        this.jdbcClient = jdbcClient;
        this.jdbcTemplate = jdbcTemplate;
    }

    public record DutyOnResult(Long sessionId, String status) {
    }

    public record LocationUpdateResult(Instant recordedAt, String status) {
    }

    public record IncidentTransitionResult(Long incidentId, Instant timestamp, String status) {
    }

    public Optional<Operator> findById(long userId) {
        return jdbcClient.sql("""
                        SELECT user_id, status, callsign, pending_off_duty
                        FROM operators
                        WHERE user_id = :id
                        """)
                .param("id", userId)
                .query(operatorRowMapper)
                .optional();
    }

    public Optional<OperatorResponse> findProfileById(long userId) {
        return jdbcClient.sql("""
                        SELECT o.user_id,
                               o.callsign,
                               o.status,
                               o.pending_off_duty,
                               cl.latitude,
                               cl.longitude,
                               cl.recorded_at
                        FROM operators o
                        LEFT JOIN current_locations cl ON cl.operator_id = o.user_id
                        WHERE o.user_id = :id
                        """)
                .param("id", userId)
                .query(profileRowMapper)
                .optional();
    }

    public List<OperatorResponse> findAllProfiles() {
        return jdbcClient.sql("""
                        SELECT o.user_id,
                               o.callsign,
                               o.status,
                               o.pending_off_duty,
                               cl.latitude,
                               cl.longitude,
                               cl.recorded_at
                        FROM operators o
                        LEFT JOIN current_locations cl ON cl.operator_id = o.user_id
                        ORDER BY o.user_id
                        """)
                .query(profileRowMapper)
                .list();
    }

    public int countResolvedSince(long operatorId, Instant since) {
        return jdbcClient.sql("""
                        SELECT COUNT(*)
                        FROM incidents
                        WHERE operator_id = :id
                          AND status = 'resolved'
                          AND resolved_at >= :since
                        """)
                .param("id", operatorId)
                .param("since", LocalDateTime.ofInstant(since, ZoneOffset.UTC))
                .query(Integer.class)
                .single();
    }

    public String promoteToOperator(long userId, String callsign) {
        return jdbcTemplate.execute(
                con -> {
                    CallableStatement cs = con.prepareCall("{CALL promote_to_operator(?, ?, ?)}");
                    cs.setLong(1, userId);
                    cs.setString(2, callsign);
                    cs.registerOutParameter(3, Types.VARCHAR);
                    return cs;
                },
                (CallableStatement cs) -> {
                    cs.execute();
                    return cs.getString(3);
                }
        );
    }

    public DutyOnResult goOnDuty(long operatorId, BigDecimal latitude, BigDecimal longitude) {
        return jdbcTemplate.execute(
                con -> {
                    CallableStatement cs = con.prepareCall("{CALL go_on_duty(?, ?, ?, ?, ?)}");
                    cs.setLong(1, operatorId);
                    cs.setBigDecimal(2, latitude);
                    cs.setBigDecimal(3, longitude);
                    cs.registerOutParameter(4, Types.BIGINT);
                    cs.registerOutParameter(5, Types.VARCHAR);
                    return cs;
                },
                (CallableStatement cs) -> {
                    cs.execute();
                    return new DutyOnResult(cs.getObject(4, Long.class), cs.getString(5));
                }
        );
    }

    public String goOffDuty(long operatorId) {
        return jdbcTemplate.execute(
                con -> {
                    CallableStatement cs = con.prepareCall("{CALL go_off_duty(?, ?)}");
                    cs.setLong(1, operatorId);
                    cs.registerOutParameter(2, Types.VARCHAR);
                    return cs;
                },
                (CallableStatement cs) -> {
                    cs.execute();
                    return cs.getString(2);
                }
        );
    }

    public LocationUpdateResult updateLocation(long operatorId, BigDecimal latitude, BigDecimal longitude) {
        return jdbcTemplate.execute(
                con -> {
                    CallableStatement cs = con.prepareCall("{CALL update_location(?, ?, ?, ?, ?)}");
                    cs.setLong(1, operatorId);
                    cs.setBigDecimal(2, latitude);
                    cs.setBigDecimal(3, longitude);
                    cs.registerOutParameter(4, Types.TIMESTAMP);
                    cs.registerOutParameter(5, Types.VARCHAR);
                    return cs;
                },
                (CallableStatement cs) -> {
                    cs.execute();
                    return new LocationUpdateResult(DbTime.read(cs, 4), cs.getString(5));
                }
        );
    }

    public IncidentTransitionResult markArrived(long operatorId) {
        return jdbcTemplate.execute(
                con -> {
                    CallableStatement cs = con.prepareCall("{CALL mark_arrived(?, ?, ?, ?)}");
                    cs.setLong(1, operatorId);
                    cs.registerOutParameter(2, Types.BIGINT);
                    cs.registerOutParameter(3, Types.TIMESTAMP);
                    cs.registerOutParameter(4, Types.VARCHAR);
                    return cs;
                },
                (CallableStatement cs) -> {
                    cs.execute();
                    return new IncidentTransitionResult(
                            cs.getObject(2, Long.class),
                            DbTime.read(cs, 3),
                            cs.getString(4)
                    );
                }
        );
    }

    public IncidentTransitionResult markResolved(long operatorId) {
        return jdbcTemplate.execute(
                con -> {
                    CallableStatement cs = con.prepareCall("{CALL mark_resolved(?, ?, ?, ?)}");
                    cs.setLong(1, operatorId);
                    cs.registerOutParameter(2, Types.BIGINT);
                    cs.registerOutParameter(3, Types.TIMESTAMP);
                    cs.registerOutParameter(4, Types.VARCHAR);
                    return cs;
                },
                (CallableStatement cs) -> {
                    cs.execute();
                    return new IncidentTransitionResult(
                            cs.getObject(2, Long.class),
                            DbTime.read(cs, 3),
                            cs.getString(4)
                    );
                }
        );
    }
}
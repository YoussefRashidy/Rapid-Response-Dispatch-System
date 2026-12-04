package com.team.dispatch.assignment;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.RowMapper;
import org.springframework.stereotype.Repository;

import java.sql.CallableStatement;
import java.sql.Types;
import java.util.List;

import static com.team.dispatch.assignment.AssignmentDtos.*;

@Repository
public class AssignmentDao {
    private final JdbcTemplate jdbcTemplate;

    public AssignmentDao(JdbcTemplate jdbcTemplate) {
        this.jdbcTemplate = jdbcTemplate;
    }

    private final RowMapper<QueueItemResponse> QUEUE_ROW_MAPPER = (rs, rowCount) -> new QueueItemResponse(
            rs.getLong("id"),
            rs.getLong("reporter_id"),
            rs.getInt("severity"),
            rs.getBigDecimal("base_weight"),
            rs.getBigDecimal("latitude"),
            rs.getBigDecimal("longitude"),
            rs.getString("description"),
            rs.getTimestamp("created_at").toLocalDateTime(),
            rs.getDouble("wait_seconds"),
            rs.getBigDecimal("effective_priority")
    );

    public List<QueueItemResponse> findPendingQueue() {
        String sql = """
                SELECT i.id,
                i.reporter_id,
                i.severity,
                sw.weight AS base_weight,
                i.latitude,
                i.longitude,
                i.description,
                i.created_at,
                ROUND(TIMESTAMPDIFF(MICROSECOND,i.created_at,NOW(3))/1000000.0,2) AS wait_seconds,
                ROUND( 
                    sw.weight + (TIMESTAMPDIFF(MICROSECOND, i.created_at, NOW(3)) / 60000000.0)
                    * CAST(sc.config_value AS DECIMAL(10, 4)),2) AS effective_priority
                FROM incidents i
                JOIN severity_weights sw ON sw.severity = i.severity
                CROSS JOIN system_config sc
                WHERE i.status = "pending" AND sc.config_key = 'aging_rate_per_min'
                ORDER BY effective_priority DESC, i.created_at ASC, i.id ASC
                """;
        return jdbcTemplate.query(sql, QUEUE_ROW_MAPPER);
    }

    public AssignmentResult assignNextItem(int maxCandidates) {
        return jdbcTemplate.execute(
                con -> {
                    var cs = con.prepareCall("{CALL assign_next_incident(?,?,?,?)}");
                    cs.setInt(1, maxCandidates);
                    cs.registerOutParameter(2, Types.BIGINT);
                    cs.registerOutParameter(3, Types.BIGINT);
                    cs.registerOutParameter(4, Types.VARCHAR);
                    return cs;
                },
                (CallableStatement cs) -> {
                    cs.execute();
                    Long incidentId = cs.getObject(2, Long.class);
                    Long operatorId = cs.getObject(3, Long.class);
                    String status = cs.getString(4);
                    return new AssignmentResult(incidentId, operatorId, status);
                }
        );
    }
}

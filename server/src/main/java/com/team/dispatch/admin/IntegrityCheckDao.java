package com.team.dispatch.admin;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.RowMapper;
import org.springframework.stereotype.Repository;

import java.util.List;

import static com.team.dispatch.admin.IntegrityCheckDtos.ActiveIncidentWithNonBusyOperatorRow;
import static com.team.dispatch.admin.IntegrityCheckDtos.BusyOperatorWithoutIncidentRow;
import static com.team.dispatch.admin.IntegrityCheckDtos.DoubleAssignmentRow;

@Repository
public class IntegrityCheckDao {

    private static final RowMapper<DoubleAssignmentRow> DOUBLE_ASSIGNMENT_ROW_MAPPER =
            (rs, rowNum) -> new DoubleAssignmentRow(
                    rs.getLong("operator_id"),
                    rs.getInt("active_incident_count"),
                    rs.getString("incident_ids")
            );

    private static final RowMapper<BusyOperatorWithoutIncidentRow> BUSY_OPERATOR_DRIFT_ROW_MAPPER =
            (rs, rowNum) -> new BusyOperatorWithoutIncidentRow(
                    rs.getLong("operator_id"),
                    rs.getString("status")
            );

    private static final RowMapper<ActiveIncidentWithNonBusyOperatorRow> ACTIVE_INCIDENT_DRIFT_ROW_MAPPER =
            (rs, rowNum) -> new ActiveIncidentWithNonBusyOperatorRow(
                    rs.getLong("incident_id"),
                    rs.getString("incident_status"),
                    rs.getLong("operator_id"),
                    rs.getString("operator_status")
            );

    private final JdbcTemplate jdbcTemplate;

    public IntegrityCheckDao(JdbcTemplate jdbcTemplate) {
        this.jdbcTemplate = jdbcTemplate;
    }

    public List<DoubleAssignmentRow> findDoubleAssignments() {
        String sql = """
                SELECT operator_id,
                       COUNT(*) AS active_incident_count,
                       GROUP_CONCAT(id ORDER BY id) AS incident_ids
                FROM incidents
                WHERE status IN ('assigned', 'arrived')
                GROUP BY operator_id
                HAVING COUNT(*) > 1
                """;
        return jdbcTemplate.query(sql, DOUBLE_ASSIGNMENT_ROW_MAPPER);
    }

    public List<BusyOperatorWithoutIncidentRow> findBusyOperatorsWithoutActiveIncident() {
        String sql = """
                SELECT o.user_id AS operator_id, o.status
                FROM operators o
                WHERE o.status = 'busy'
                  AND NOT EXISTS (
                      SELECT 1
                      FROM incidents i
                      WHERE i.operator_id = o.user_id
                        AND i.status IN ('assigned', 'arrived')
                  )
                """;
        return jdbcTemplate.query(sql, BUSY_OPERATOR_DRIFT_ROW_MAPPER);
    }

    public List<ActiveIncidentWithNonBusyOperatorRow> findActiveIncidentsWithNonBusyOperator() {
        String sql = """
                SELECT i.id AS incident_id,
                       i.status AS incident_status,
                       o.user_id AS operator_id,
                       o.status AS operator_status
                FROM incidents i
                JOIN operators o ON o.user_id = i.operator_id
                WHERE i.status IN ('assigned', 'arrived')
                  AND o.status <> 'busy'
                """;
        return jdbcTemplate.query(sql, ACTIVE_INCIDENT_DRIFT_ROW_MAPPER);
    }
}

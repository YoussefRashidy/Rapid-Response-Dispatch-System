package com.team.dispatch.incident;

import com.team.dispatch.common.DbTime;
import com.team.dispatch.incident.Incident.AssignedOperator;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.RowMapper;
import org.springframework.jdbc.core.namedparam.MapSqlParameterSource;
import org.springframework.jdbc.core.namedparam.NamedParameterJdbcTemplate;
import org.springframework.jdbc.support.GeneratedKeyHolder;
import org.springframework.jdbc.support.KeyHolder;
import org.springframework.stereotype.Repository;

import java.math.BigDecimal;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.Instant;
import java.util.Collection;
import java.util.List;
import java.util.Optional;

@Repository
public class IncidentDao {

    private static final String SELECT_INCIDENT =
            """
            SELECT i.id, i.reporter_id, i.operator_id, i.severity, i.latitude, i.longitude, i.description,
                   i.status, i.created_at, i.assigned_at, i.arrived_at, i.resolved_at,
                   u.full_name    AS operator_name,
                   o.callsign     AS operator_callsign,
                   cl.latitude    AS operator_latitude,
                   cl.longitude   AS operator_longitude,
                   cl.recorded_at AS operator_position_at
            FROM incidents i
            LEFT JOIN operators o ON o.user_id = i.operator_id
            LEFT JOIN users u ON u.id = i.operator_id
            -- the position is shared only while the operator is on this incident
            LEFT JOIN current_locations cl
                   ON cl.operator_id = i.operator_id AND i.status IN ('assigned', 'arrived')
            """;

    private final JdbcTemplate jdbc;
    private final NamedParameterJdbcTemplate namedJdbc;
    private final RowMapper<Incident> incidentRowMapper = (rs, rowNum) -> new Incident(
            rs.getLong("id"),
            rs.getLong("reporter_id"),
            rs.getObject("operator_id", Long.class),          // null while unassigned
            rs.getInt("severity"),
            rs.getBigDecimal("latitude"),
            rs.getBigDecimal("longitude"),
            rs.getString("description"),
            rs.getString("status"),
            DbTime.read(rs, "created_at"),
            DbTime.read(rs, "assigned_at"),  // null until it happens
            DbTime.read(rs, "arrived_at"),
            DbTime.read(rs, "resolved_at"),
            mapOperator(rs)
    );

    public IncidentDao(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
        this.namedJdbc = new NamedParameterJdbcTemplate(jdbc);
    }


    private static AssignedOperator mapOperator(ResultSet rs) throws SQLException {
        String callsign = rs.getString("operator_callsign");
        if (callsign == null) {
            return null;
        }
        return new AssignedOperator(
                rs.getString("operator_name"),
                callsign,
                rs.getBigDecimal("operator_latitude"),
                rs.getBigDecimal("operator_longitude"),
                DbTime.read(rs, "operator_position_at"));
    }

    public long insert(long reporterId, int severity, BigDecimal latitude, BigDecimal longitude, String description) {
        String sql = "INSERT INTO incidents (reporter_id, severity, latitude, longitude, description) "
                + "VALUES (:reporterId, :severity, :latitude, :longitude, :description)";

        MapSqlParameterSource params = new MapSqlParameterSource()
                .addValue("reporterId", reporterId)
                .addValue("severity", severity)
                .addValue("latitude", latitude)
                .addValue("longitude", longitude)
                .addValue("description", description);

        KeyHolder keyHolder = new GeneratedKeyHolder();
        namedJdbc.update(sql, params, keyHolder);   // also asks MySQL for the generated id

        Number key = keyHolder.getKey();
        if (key == null) {
            throw new IllegalStateException("Insert into incidents returned no generated id");
        }
        return key.longValue();
    }

    public Optional<Incident> findById(long id) {
        List<Incident> incidents = jdbc.query(SELECT_INCIDENT + "WHERE i.id = ?", incidentRowMapper, id);
        if (incidents.isEmpty()) {
            return Optional.empty();
        }
        return Optional.of(incidents.getFirst());
    }

    // The operator's current mission. uq_incidents_active_operator allows at most one
    public Optional<Incident> findActiveByOperator(long operatorId) {
        return jdbc.query(SELECT_INCIDENT + "WHERE i.active_operator_id = ?", incidentRowMapper, operatorId)
                .stream()
                .findFirst();
    }

    public record ActiveMission(long operatorId, long incidentId, long reporterId) {
    }

    // Who is waiting for each of these operators. Idle operators are left out
    public List<ActiveMission> findActiveMissions(Collection<Long> operatorIds) {
        return namedJdbc.query("""
                SELECT active_operator_id, id, reporter_id
                FROM incidents
                WHERE active_operator_id IN (:operatorIds)
                """,
                new MapSqlParameterSource("operatorIds", operatorIds),
                (rs, rowNum) -> new ActiveMission(
                        rs.getLong("active_operator_id"), rs.getLong("id"), rs.getLong("reporter_id")));
    }

    // Everything that is not resolved yet, oldest first
    public List<Incident> findActive() {
        return jdbc.query(SELECT_INCIDENT + "WHERE i.status IN ('pending', 'assigned', 'arrived') "
                + "ORDER BY i.created_at, i.id", incidentRowMapper);
    }

    // Newest first. Uses the index MySQL creates for the reporter_id foreign key
    public List<Incident> findByReporter(long reporterId) {
        return jdbc.query(SELECT_INCIDENT + "WHERE i.reporter_id = ? ORDER BY i.created_at DESC, i.id DESC",
                incidentRowMapper, reporterId);
    }
}
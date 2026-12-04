package com.team.dispatch.incident;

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
import java.time.LocalDateTime;
import java.util.List;
import java.util.Optional;

@Repository
public class IncidentDao {

    private static final String SELECT_INCIDENT =
            "SELECT id, reporter_id, operator_id, severity, latitude, longitude, description, "
                    + "status, created_at, assigned_at, arrived_at, resolved_at FROM incidents ";

    private final JdbcTemplate jdbc;
    private final NamedParameterJdbcTemplate namedJdbc;
    private final IncidentRowMapper incidentRowMapper = new IncidentRowMapper();

    public IncidentDao(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
        this.namedJdbc = new NamedParameterJdbcTemplate(jdbc);
    }

    private static class IncidentRowMapper implements RowMapper<Incident> {
        @Override
        public Incident mapRow(ResultSet rs, int rowNum) throws SQLException {
            return new Incident(
                    rs.getLong("id"),
                    rs.getLong("reporter_id"),
                    rs.getObject("operator_id", Long.class),          // null while unassigned
                    rs.getInt("severity"),
                    rs.getBigDecimal("latitude"),
                    rs.getBigDecimal("longitude"),
                    rs.getString("description"),
                    rs.getString("status"),
                    rs.getObject("created_at", LocalDateTime.class),
                    rs.getObject("assigned_at", LocalDateTime.class),  // null until it happens
                    rs.getObject("arrived_at", LocalDateTime.class),
                    rs.getObject("resolved_at", LocalDateTime.class));
        }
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
        List<Incident> incidents = jdbc.query(SELECT_INCIDENT + "WHERE id = ?", incidentRowMapper, id);
        if (incidents.isEmpty()) {
            return Optional.empty();
        }
        return Optional.of(incidents.getFirst());
    }

    // Newest first. Uses the index MySQL creates for the reporter_id foreign key
    public List<Incident> findByReporter(long reporterId) {
        return jdbc.query(SELECT_INCIDENT + "WHERE reporter_id = ? ORDER BY created_at DESC, id DESC",
                incidentRowMapper, reporterId);
    }
}
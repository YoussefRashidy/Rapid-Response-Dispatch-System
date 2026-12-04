package com.team.dispatch.operator.location;

import org.springframework.jdbc.core.RowMapper;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

import java.math.BigDecimal;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.Instant;
import java.util.List;
import java.util.Optional;

@Repository
public class LocationDao {

    private final JdbcClient jdbcClient;
    private final LocationRowMapper locationRowMapper = new LocationRowMapper();

    public LocationDao(JdbcClient jdbcClient) {
        this.jdbcClient = jdbcClient;
    }

    private static class LocationRowMapper implements RowMapper<Location> {
        public Location mapRow(ResultSet rs, int rowNum) throws SQLException {
            Long id = rs.getLong("operator_id");
            BigDecimal latitude = rs.getBigDecimal("latitude");
            BigDecimal longitude = rs.getBigDecimal("longitude");
            Instant recordedAt = rs.getTimestamp("recorded_at").toInstant();

            return new Location(id, latitude, longitude, recordedAt);
        }
    }

    public void insertLocation(Long id, BigDecimal latitude, BigDecimal longitude) {
        jdbcClient.sql("""
                        INSERT INTO current_locations (operator_id, latitude, longitude, recorded_at)
                        VALUES (:operator_id, :latitude, :longitude, :recorded_at)
                        """)
                .param("operator_id", id)
                .param("latitude", latitude)
                .param("longitude", longitude)
                .param("recorded_at", Instant.now())
                .update();
    }

    public Optional<Location> findOperatorLocationById(Long id) {
        return jdbcClient.sql("""
                        SELECT *
                        FROM current_locations
                        WHERE operator_id = :id
                        """)
                .param("id", id)
                .query(locationRowMapper)
                .optional();
    }

    public List<Location> findAllOperatorsLocations() {
        return jdbcClient.sql("""
                        SELECT *
                        FROM current_locations
                        ORDER BY operator_id
                        """)
                .query(locationRowMapper)
                .list();
    }

    public boolean updateOperatorLocation(Long id, BigDecimal latitude, BigDecimal longitude) {
        int affectedRows = jdbcClient.sql("""
                            UPDATE current_locations
                            SET latitude = :latitude,
                                longitude = :longitude,
                                recorded_at = :recordedAt
                            WHERE operator_id = :id
                        """)
                .param("latitude", latitude)
                .param("longitude", longitude)
                .param("recordedAt", Instant.now())
                .param("id", id)
                .update();
        return affectedRows > 0;
    }
}

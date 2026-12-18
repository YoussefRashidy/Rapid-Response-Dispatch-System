package com.team.dispatch.admin;

import com.team.dispatch.admin.DashboardDtos.FeedEvent;
import com.team.dispatch.admin.DashboardDtos.FeedEventType;
import com.team.dispatch.admin.DashboardDtos.HourlyCount;
import com.team.dispatch.admin.DashboardDtos.LiveCounts;
import com.team.dispatch.admin.DashboardDtos.ResponseTime;
import com.team.dispatch.common.DbTime;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;

@Repository
public class DashboardDao {

    private final JdbcClient jdbcClient;

    public DashboardDao(JdbcClient jdbcClient) {
        this.jdbcClient = jdbcClient;
    }

    public LiveCounts findLiveCounts() {
        return jdbcClient.sql("""
                        SELECT active_incidents, waiting_incidents, available_units, busy_units, on_duty_units
                        FROM v_live_counts
                        """)
                .query((rs, rowNum) -> new LiveCounts(
                        rs.getInt("active_incidents"),
                        rs.getInt("waiting_incidents"),
                        rs.getInt("available_units"),
                        rs.getInt("busy_units"),
                        rs.getInt("on_duty_units")))
                .single();
    }

    // Incidents whose operator arrived inside the window
    public ResponseTime findResponseTime(Instant from, Instant to) {
        return jdbcClient.sql("""
                        SELECT AVG(response_seconds) AS avg_seconds,
                               MIN(response_seconds) AS min_seconds,
                               MAX(response_seconds) AS max_seconds,
                               COUNT(*)              AS arrived
                        FROM v_response_times
                        WHERE arrived_at >= :from AND arrived_at < :to
                        """)
                .param("from", DbTime.param(from))
                .param("to", DbTime.param(to))
                .query((rs, rowNum) -> new ResponseTime(
                        readDouble(rs, "avg_seconds"),
                        readDouble(rs, "min_seconds"),
                        readDouble(rs, "max_seconds"),
                        rs.getInt("arrived")))
                .single();
    }

    // Mission time / on-duty time. Each mission and shift counts only for the part inside the window,
    // and an open one counts until the end of the window. Null when nobody was on duty.
    public Double findUtilization(Instant from, Instant to) {
        return jdbcClient.sql("""
                        SELECT (SELECT COALESCE(SUM(TIMESTAMPDIFF(MICROSECOND,
                                                                  GREATEST(started_at, :from),
                                                                  LEAST(COALESCE(ended_at, :to), :to))), 0)
                                FROM v_missions
                                WHERE started_at < :to AND (ended_at IS NULL OR ended_at > :from))
                               /
                               (SELECT NULLIF(SUM(TIMESTAMPDIFF(MICROSECOND,
                                                                GREATEST(started_at, :from),
                                                                LEAST(COALESCE(ended_at, :to), :to))), 0)
                                FROM duty_sessions
                                WHERE started_at < :to AND (ended_at IS NULL OR ended_at > :from)) AS utilization
                        """)
                .param("from", DbTime.param(from))
                .param("to", DbTime.param(to))
                .query((rs, rowNum) -> new UtilizationRow(readDouble(rs, "utilization")))
                .single()
                .value();
    }

    private record UtilizationRow(Double value) {
    }

    // One row per clock hour the window touches, including hours without incidents
    public List<HourlyCount> findIncidentsPerHour(Instant from, Instant to) {
        return jdbcClient.sql("""
                        WITH RECURSIVE hours (hour_start) AS (
                            SELECT CAST(DATE_FORMAT(:from, '%Y-%m-%d %H:00:00') AS DATETIME(3))
                            UNION ALL
                            SELECT hour_start + INTERVAL 1 HOUR
                            FROM hours
                            WHERE hour_start + INTERVAL 1 HOUR < :to
                        ),
                        reported (hour_start, incidents) AS (
                            SELECT CAST(DATE_FORMAT(created_at, '%Y-%m-%d %H:00:00') AS DATETIME(3)) AS h, COUNT(*)
                            FROM incidents
                            WHERE created_at >= :from AND created_at < :to
                            GROUP BY h
                        )
                        SELECT h.hour_start, COALESCE(r.incidents, 0) AS incidents
                        FROM hours h
                        LEFT JOIN reported r ON r.hour_start = h.hour_start
                        ORDER BY h.hour_start
                        """)
                .param("from", DbTime.param(from))
                .param("to", DbTime.param(to))
                .query((rs, rowNum) -> new HourlyCount(DbTime.read(rs, "hour_start"), rs.getInt("incidents")))
                .list();
    }

    /**
     * Newest first. Each lifecycle timestamp is one event type, and each type is read and limited on
     * its own, so MySQL never sorts the whole history to return one page.
     */
    public List<FeedEvent> findFeed(FeedCursor before, int limit) {
        List<String> branches = new ArrayList<>();
        for (FeedEventType type : FeedEventType.values()) {
            branches.add(feedBranch(type, before));
        }
        String sql = """
                SELECT e.type_rank, e.event_at, i.id, i.severity, i.status, i.latitude, i.longitude, o.callsign
                FROM (SELECT * FROM (%s) AS merged
                      ORDER BY event_at DESC, incident_id DESC, type_rank DESC
                      LIMIT :limit) AS e
                JOIN incidents i ON i.id = e.incident_id
                LEFT JOIN operators o ON o.user_id = i.operator_id
                ORDER BY e.event_at DESC, e.incident_id DESC, e.type_rank DESC
                """.formatted(String.join(" UNION ALL ", branches));

        JdbcClient.StatementSpec query = jdbcClient.sql(sql).param("limit", limit);
        if (before != null) {
            query = query.param("at", DbTime.param(before.at())).param("incidentId", before.incidentId());
        }
        return query.query((rs, rowNum) -> mapEvent(rs)).list();
    }

    // Column names come from the fixed list below, never from the request
    private static String feedBranch(FeedEventType type, FeedCursor before) {
        String column = switch (type) {
            case REPORTED -> "created_at";
            case ASSIGNED -> "assigned_at";
            case ARRIVED -> "arrived_at";
            case RESOLVED -> "resolved_at";
        };
        String filter = column + " IS NOT NULL";
        if (before != null) {
            // At the cursor's own time, the cursor's incident still has its earlier event types left
            String sameTime = type.ordinal() < before.type().ordinal() ? "id <= :incidentId" : "id < :incidentId";
            filter = "%1$s <= :at AND (%1$s < :at OR %2$s)".formatted(column, sameTime);
        }
        return "(SELECT id AS incident_id, %1$s AS event_at, %2$d AS type_rank FROM incidents "
                .formatted(column, type.ordinal())
                + "WHERE " + filter + " ORDER BY " + column + " DESC, id DESC LIMIT :limit)";
    }

    private static FeedEvent mapEvent(ResultSet rs) throws SQLException {
        FeedEventType type = FeedEventType.values()[rs.getInt("type_rank")];
        long incidentId = rs.getLong("id");
        return new FeedEvent(
                incidentId + "-" + type,
                type,
                DbTime.read(rs, "event_at"),
                incidentId,
                rs.getInt("severity"),
                rs.getString("status"),
                rs.getBigDecimal("latitude"),
                rs.getBigDecimal("longitude"),
                type == FeedEventType.REPORTED ? null : rs.getString("callsign"));
    }

    private static Double readDouble(ResultSet rs, String column) throws SQLException {
        double value = rs.getDouble(column);
        return rs.wasNull() ? null : value;
    }
}

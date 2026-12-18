package com.team.dispatch.common;

import java.sql.CallableStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.time.Instant;
import java.time.LocalDateTime;
import java.time.ZoneOffset;

/**
 * DATETIME columns hold UTC but carry no zone. Reading them as LocalDateTime keeps the stored value
 * exactly as it is, so the result does not depend on the time zone of the machine.
 */
public final class DbTime {

    private DbTime() {
    }

    public static Instant read(ResultSet rs, String column) throws SQLException {
        return toInstant(rs.getObject(column, LocalDateTime.class));
    }

    public static Instant read(CallableStatement cs, int index) throws SQLException {
        return toInstant(cs.getObject(index, LocalDateTime.class));
    }

    /** The value to bind when comparing a column with an Instant. */
    public static LocalDateTime param(Instant instant) {
        return LocalDateTime.ofInstant(instant, ZoneOffset.UTC);
    }

    private static Instant toInstant(LocalDateTime utc) {
        return utc == null ? null : utc.toInstant(ZoneOffset.UTC);
    }
}

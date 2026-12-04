package com.team.dispatch.operator;

import org.springframework.jdbc.core.RowMapper;
import org.springframework.jdbc.core.simple.JdbcClient;
import org.springframework.stereotype.Repository;

import java.sql.ResultSet;
import java.sql.SQLException;
import java.util.List;
import java.util.Optional;

@Repository
public class OperatorDao {

    private final JdbcClient jdbcClient;
    private final OperatorRowMapper operatorRowMapper = new OperatorRowMapper();

    public OperatorDao(JdbcClient jdbcClient) {
        this.jdbcClient = jdbcClient;
    }

    private static class OperatorRowMapper implements RowMapper<Operator> {
        public Operator mapRow(ResultSet rs, int rowNum) throws SQLException {
            long id = rs.getLong("user_id");
            Status status = Status.fromDb(rs.getString("status"));
            String callsign = rs.getString("callsign");

            return new Operator(id, status, callsign);
        }
    }

    public void insertOperator(long id, Status status, String callsign) {
        jdbcClient.sql("""
                        INSERT INTO operators (user_id, status, callsign)
                        VALUES (:user_id, :status, :callsign)
                        """)
                .param("user_id", id)
                .param("status", status.dbValue())
                .param("callsign", callsign)
                .update();
    }

    public Optional<Operator> findById(Long id) {
        return jdbcClient.sql("""
                        SELECT *
                        FROM operators
                        WHERE user_id = :id
                        """)
                .param("id", id)
                .query(operatorRowMapper)
                .optional();
    }

    public List<Operator> findAll() {
        return jdbcClient.sql("""
                        SELECT *
                        FROM operators
                        ORDER BY user_id
                        """)
                .query(operatorRowMapper)
                .list();
    }

    public boolean updateOperatorStatus(Long id, Status newStatus) {
        int affectedRows = jdbcClient.sql("""
                            UPDATE operators
                            SET status = :newStatus
                            WHERE user_id = :id
                        """)
                .param("newStatus", newStatus.dbValue())
                .param("id", id)
                .update();
        return affectedRows > 0;
    }
}

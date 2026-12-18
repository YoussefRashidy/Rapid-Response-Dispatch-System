package com.team.dispatch.auth;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.jdbc.core.RowMapper;
import org.springframework.stereotype.Repository;

import java.sql.CallableStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Types;
import java.util.List;
import java.util.Optional;

@Repository
public class UserDao {

    private final JdbcTemplate jdbc;
    private final UserRowMapper userRowMapper = new UserRowMapper();

    public UserDao(JdbcTemplate jdbc) {
        this.jdbc = jdbc;
    }

    // Turns one row of the users table into one User object
    private static class UserRowMapper implements RowMapper<User> {
        @Override
        public User mapRow(ResultSet rs, int rowNum) throws SQLException {
            long id = rs.getLong("id");
            Role role = Role.fromDb(rs.getString("role"));
            String fullName = rs.getString("full_name");
            String email = rs.getString("email");
            String passwordHash = rs.getString("password_hash");
            String phone = rs.getString("phone");   // null if the column is NULL
            return new User(id, role, fullName, email, passwordHash, phone);
        }
    }

    public Optional<User> findByEmail(String email) {
        String sql = "SELECT id, role, full_name, email, password_hash, phone FROM users WHERE email = ?";
        List<User> users = jdbc.query(sql, userRowMapper, email);
        if (users.isEmpty())
            return Optional.empty();

        return Optional.of(users.getFirst());
    }

    public Optional<User> findById(long id) {
        String sql = "SELECT id, role, full_name, email, password_hash, phone FROM users WHERE id = ?";
        List<User> users = jdbc.query(sql, userRowMapper, id);
        if (users.isEmpty())
            return Optional.empty();

        return Optional.of(users.getFirst());
    }

    public long insert(Role role, String fullName, String email, String passwordHash, String phone) {
        String insertSql = "INSERT INTO users (role, full_name, email, password_hash, phone) VALUES (?, ?, ?, ?, ?)";
        jdbc.update(insertSql, role.dbValue(), fullName, email, passwordHash, phone);

        String idSql = "SELECT id FROM users WHERE email = ?";
        Long id = jdbc.queryForObject(idSql, Long.class, email);
        return id;
    }

    public record OperatorRegistration(Long userId, String status) {
    }

    // Creates the user and the operator profile together
    public OperatorRegistration registerOperator(String fullName, String email, String passwordHash, String phone) {
        return jdbc.execute(
                con -> {
                    CallableStatement cs = con.prepareCall("{CALL register_operator(?, ?, ?, ?, ?, ?)}");
                    cs.setString(1, fullName);
                    cs.setString(2, email);
                    cs.setString(3, passwordHash);
                    cs.setString(4, phone);
                    cs.registerOutParameter(5, Types.BIGINT);
                    cs.registerOutParameter(6, Types.VARCHAR);
                    return cs;
                },
                (CallableStatement cs) -> {
                    cs.execute();
                    return new OperatorRegistration(cs.getObject(5, Long.class), cs.getString(6));
                }
        );
    }
}

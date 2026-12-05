package com.team.dispatch.admin;

import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Repository;

import java.util.Optional;

@Repository
public class SystemConfigDao {
    private final JdbcTemplate jdbcTemplate ;

    public SystemConfigDao(JdbcTemplate jdbcTemplate) {
        this.jdbcTemplate = jdbcTemplate;
    }

    public Optional<String> findValue(String key){
        String sql = "SELECT config_value from system_config where config_key = ?" ;
        return jdbcTemplate.query(sql, (rs,rowNum) -> rs.getString("config_value"), key).stream().findFirst() ;
    }

    public int getInt(String key , int defaultValue){
        return findValue(key).map(val -> {
            try {
                return Integer.parseInt(val.trim()) ;
            } catch (NumberFormatException _ ){
                return defaultValue ;
            }
        }).orElse(defaultValue) ;
    }
}

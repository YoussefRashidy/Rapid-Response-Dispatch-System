package com.team.dispatch.auth;

import io.jsonwebtoken.Claims;
import io.jsonwebtoken.Jwts;
import io.jsonwebtoken.security.Keys;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import javax.crypto.SecretKey;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.Date;
import java.util.concurrent.TimeUnit;

@Service
public class JwtService {

    /** Who a valid token belongs to. */
    public record TokenUser(long id, Role role, Instant expiresAt) {
    }

    private final SecretKey key;
    private final long expirationMs;

    public JwtService(@Value("${jwt.secret}") String secret,
                      @Value("${jwt.expiration-hours}") long expirationHours) {
        this.key = Keys.hmacShaKeyFor(secret.getBytes(StandardCharsets.UTF_8));
        this.expirationMs = TimeUnit.HOURS.toMillis(expirationHours);
    }

    public String generateToken(long userId, String role) {
        Date now = new Date();
        return Jwts.builder()
                .subject(String.valueOf(userId))
                .claim("role", role)
                .issuedAt(now)
                .expiration(new Date(now.getTime() + expirationMs))
                .signWith(key)
                .compact();
    }

    // Throws JwtException if the token is invalid, tampered with or expired.
    public Claims parse(String token) {
        return Jwts.parser()
                .verifyWith(key)
                .build()
                .parseSignedClaims(token)
                .getPayload();
    }

    /** Throws JwtException or IllegalArgumentException if the token is not valid or a claim is missing. */
    public TokenUser readUser(String token) {
        Claims claims = parse(token);
        if (claims.getSubject() == null || claims.getExpiration() == null) {
            throw new IllegalArgumentException("Missing required token claims");
        }
        return new TokenUser(
                Long.parseLong(claims.getSubject()),
                Role.fromDb(claims.get("role", String.class)),
                claims.getExpiration().toInstant());
    }
}
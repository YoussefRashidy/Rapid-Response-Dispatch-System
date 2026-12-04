package com.team.dispatch.auth;

import com.team.dispatch.auth.AuthDtos.AuthResponse;
import com.team.dispatch.auth.AuthDtos.LoginRequest;
import com.team.dispatch.auth.AuthDtos.SignupRequest;
import com.team.dispatch.auth.AuthDtos.MeResponse;
import com.team.dispatch.common.ApiException;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.HttpStatus;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;

@Service
public class AuthService {

    private final UserDao userDao;
    private final PasswordEncoder passwordEncoder;
    private final JwtService jwtService;

    public AuthService(UserDao userDao, PasswordEncoder passwordEncoder, JwtService jwtService) {
        this.userDao = userDao;
        this.passwordEncoder = passwordEncoder;
        this.jwtService = jwtService;
    }

    public AuthResponse signup(SignupRequest request) {
        String email = request.email().trim().toLowerCase();
        String fullName = request.fullName().trim();
        String phone = (request.phone() == null || request.phone().isBlank()) ? null : request.phone().trim();
        String hash = passwordEncoder.encode(request.password());

        long id;
        try {
            id = userDao.insert(Role.CITIZEN, fullName, email, hash, phone);
        } catch (DuplicateKeyException e) {
            throw new ApiException(HttpStatus.CONFLICT, "Email is already registered");
        }

        String token = jwtService.generateToken(id, Role.CITIZEN.dbValue());
        return new AuthResponse(token, id, Role.CITIZEN, fullName);
    }

    public AuthResponse login(LoginRequest request) {
        String email = request.email().trim().toLowerCase();

        User user = userDao.findByEmail(email)
                .filter(u -> passwordEncoder.matches(request.password(), u.passwordHash()))
                .orElseThrow(() -> new ApiException(HttpStatus.UNAUTHORIZED, "Invalid email or password"));

        String token = jwtService.generateToken(user.id(), user.role().dbValue());
        return new AuthResponse(token, user.id(), user.role(), user.fullName());
    }

    public MeResponse getCurrentUser(long userId) {
        var user = userDao.findById(userId)
                .orElseThrow(() -> new ApiException(HttpStatus.NOT_FOUND, "User not found"));

        return new AuthDtos.MeResponse(
                user.id(),
                user.email(),
                Role.fromDb(String.valueOf(user.role())).name()
        );
    }
}
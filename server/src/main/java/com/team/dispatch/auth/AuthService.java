package com.team.dispatch.auth;

import com.team.dispatch.auth.AuthDtos.AuthResponse;
import com.team.dispatch.auth.AuthDtos.LoginRequest;
import com.team.dispatch.auth.AuthDtos.SignupRequest;
import com.team.dispatch.auth.AuthDtos.MeResponse;
import com.team.dispatch.common.ApiException;
import com.team.dispatch.realtime.LiveEvents.OperatorChanged;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.dao.DuplicateKeyException;
import org.springframework.http.HttpStatus;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;

@Service
public class AuthService {

    private final UserDao userDao;
    private final PasswordEncoder passwordEncoder;
    private final JwtService jwtService;
    private final ApplicationEventPublisher events;

    public AuthService(UserDao userDao, PasswordEncoder passwordEncoder, JwtService jwtService,
                       ApplicationEventPublisher events) {
        this.userDao = userDao;
        this.passwordEncoder = passwordEncoder;
        this.jwtService = jwtService;
        this.events = events;
    }

    public AuthResponse signup(SignupRequest request) {
        Role role = request.role() == null ? Role.CITIZEN : request.role();
        if (role == Role.ADMIN) {
            throw new ApiException(HttpStatus.BAD_REQUEST, "Role must be CITIZEN or OPERATOR");
        }

        String email = request.email().trim().toLowerCase();
        String fullName = request.fullName().trim();
        String phone = (request.phone() == null || request.phone().isBlank()) ? null : request.phone().trim();
        String hash = passwordEncoder.encode(request.password());

        long id = role == Role.OPERATOR
                ? registerOperator(fullName, email, hash, phone)
                : registerCitizen(fullName, email, hash, phone);
        if (role == Role.OPERATOR) {
            events.publishEvent(new OperatorChanged(id));
        }

        String token = jwtService.generateToken(id, role.dbValue());
        return new AuthResponse(token, id, role, fullName);
    }

    private long registerCitizen(String fullName, String email, String hash, String phone) {
        try {
            return userDao.insert(Role.CITIZEN, fullName, email, hash, phone);
        } catch (DuplicateKeyException e) {
            throw emailTaken();
        }
    }

    private long registerOperator(String fullName, String email, String hash, String phone) {
        var result = userDao.registerOperator(fullName, email, hash, phone);
        return switch (String.valueOf(result.status())) {
            case "REGISTERED" -> result.userId();
            case "DUPLICATE_EMAIL" -> throw emailTaken();
            case "DUPLICATE_CALLSIGN" ->
                    throw new ApiException(HttpStatus.CONFLICT, "Could not generate a free callsign, please try again");
            default -> throw new IllegalStateException("Unexpected register_operator status: " + result.status());
        };
    }

    private static ApiException emailTaken() {
        return new ApiException(HttpStatus.CONFLICT, "Email is already registered");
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
                user.fullName(),
                user.email(),
                Role.fromDb(String.valueOf(user.role())).name()
        );
    }
}
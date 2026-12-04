package com.team.dispatch.auth;

import com.team.dispatch.auth.AuthDtos.AuthResponse;
import com.team.dispatch.auth.AuthDtos.MeResponse;
import com.team.dispatch.auth.AuthDtos.LoginRequest;
import com.team.dispatch.auth.AuthDtos.SignupRequest;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/auth")
public class AuthController {

    private final AuthService authService;

    public AuthController(AuthService authService) {
        this.authService = authService;
    }

    @PostMapping("/signup")
    @ResponseStatus(HttpStatus.CREATED) // this will return (201 Created) instead of (200 OK)
    public AuthResponse signup(@Valid @RequestBody SignupRequest request) {
        return authService.signup(request);
    }

    @PostMapping("/login")
    public AuthResponse login(@Valid @RequestBody LoginRequest request) {
        return authService.login(request);
    }

    @GetMapping("/me")
    public MeResponse me(Authentication authentication) {
        long userId = (Long) authentication.getPrincipal();
        return authService.getCurrentUser(userId);
    }
}
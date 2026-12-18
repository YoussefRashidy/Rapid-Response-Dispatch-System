package com.team.dispatch.auth;

import jakarta.validation.constraints.Email;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;

public final class AuthDtos {

    public record SignupRequest(
            @NotBlank @Size(max = 120) String fullName,
            @NotBlank @Email @Size(max = 255) String email,
            @NotBlank @Size(min = 8, max = 72) String password,
            @Size(max = 30) String phone,
            Role role) {     // optional: citizen when missing, never admin
    }

    public record LoginRequest(
            @NotBlank String email,
            @NotBlank String password) {
    }

    public record AuthResponse(
            String token,
            long userId,
            Role role,
            String fullName) {
    }

    public record MeResponse(
            long id,
            String fullName,
            String email,
            String role) {
    }
}
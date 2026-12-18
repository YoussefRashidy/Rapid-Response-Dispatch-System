package com.team.dispatch.auth;

import com.team.dispatch.auth.UserDao.OperatorRegistration;
import com.team.dispatch.config.SecurityConfig;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.http.MediaType;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.ResultActions;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.options;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.header;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@WebMvcTest(AuthController.class)
@Import({SecurityConfig.class, JwtService.class, AuthService.class})
@TestPropertySource(properties = {
        "jwt.secret=test-only-secret-key-with-at-least-32-bytes",
        "jwt.expiration-hours=1",
        "app.cors.allowed-origins=http://localhost:5173"
})
class SignupTest {

    @Autowired
    private MockMvc mockMvc;

    @MockitoBean
    private UserDao userDao;

    @Test
    void operatorSignsUpDirectly() throws Exception {
        when(userDao.registerOperator(eq("Alex Rivera"), eq("alex@example.com"), any(), any()))
                .thenReturn(new OperatorRegistration(7L, "REGISTERED"));

        signup("\"OPERATOR\"")
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.userId").value(7))
                .andExpect(jsonPath("$.role").value("OPERATOR"))
                .andExpect(jsonPath("$.token").isNotEmpty());
    }

    @Test
    void missingRoleMeansCitizen() throws Exception {
        when(userDao.insert(eq(Role.CITIZEN), any(), any(), any(), any())).thenReturn(8L);

        signup("null")
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.role").value("CITIZEN"));
    }

    @Test
    void adminSignupIsRejected() throws Exception {
        signup("\"ADMIN\"").andExpect(status().isBadRequest());
        verifyNoInteractions(userDao);
    }

    @Test
    void unknownRoleIsRejected() throws Exception {
        signup("\"BOSS\"")
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.error").value("Bad Request"));
        verifyNoInteractions(userDao);
    }

    @Test
    void duplicateOperatorEmailIsConflict() throws Exception {
        when(userDao.registerOperator(any(), any(), any(), any()))
                .thenReturn(new OperatorRegistration(null, "DUPLICATE_EMAIL"));

        signup("\"OPERATOR\"").andExpect(status().isConflict());
    }

    @Test
    void onlyConfiguredOriginsPassCors() throws Exception {
        preflight("http://localhost:5173")
                .andExpect(status().isOk())
                .andExpect(header().string("Access-Control-Allow-Origin", "http://localhost:5173"));
        preflight("http://evil.example").andExpect(status().isForbidden());
    }

    private ResultActions signup(String roleJson) throws Exception {
        return mockMvc.perform(post("/api/auth/signup")
                .contentType(MediaType.APPLICATION_JSON)
                .content("""
                        {"fullName": "Alex Rivera", "email": "Alex@example.com",
                         "password": "password123", "role": %s}
                        """.formatted(roleJson)));
    }

    private ResultActions preflight(String origin) throws Exception {
        return mockMvc.perform(options("/api/admin/queue")
                .header("Origin", origin)
                .header("Access-Control-Request-Method", "GET")
                .header("Access-Control-Request-Headers", "authorization"));
    }
}

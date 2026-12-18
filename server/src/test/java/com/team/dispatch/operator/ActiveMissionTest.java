package com.team.dispatch.operator;

import com.team.dispatch.auth.JwtService;
import com.team.dispatch.config.SecurityConfig;
import com.team.dispatch.incident.Incident.AssignedOperator;
import com.team.dispatch.incident.IncidentDtos.IncidentResponse;
import com.team.dispatch.incident.IncidentService;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

import java.math.BigDecimal;
import java.time.Instant;
import java.util.Optional;

import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@WebMvcTest(OperatorController.class)
@Import({SecurityConfig.class, JwtService.class})
@TestPropertySource(properties = {
        "jwt.secret=test-only-secret-key-with-at-least-32-bytes",
        "jwt.expiration-hours=1"
})
class ActiveMissionTest {

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    private JwtService jwtService;

    @MockitoBean
    private OperatorService operatorService;

    @MockitoBean
    private IncidentService incidentService;

    @Test
    void returnsTheActiveIncidentWithUtcTimes() throws Exception {
        BigDecimal lat = new BigDecimal("31.200000");
        BigDecimal lng = new BigDecimal("29.910000");
        Instant created = Instant.parse("2026-12-18T10:11:00.250Z");
        when(incidentService.getActiveMission(7L)).thenReturn(Optional.of(new IncidentResponse(
                42L, 3L, 7L, 5, lat, lng, "Collision", "assigned", created, created, null, null,
                new AssignedOperator("Alex Rivera", "OP-7", lat, lng, created))));

        mockMvc.perform(get("/api/operators/me/mission").header("Authorization", bearer("operator")))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.id").value(42))
                .andExpect(jsonPath("$.createdAt").value("2026-12-18T10:11:00.250Z"))
                .andExpect(jsonPath("$.operator.callsign").value("OP-7"));
    }

    @Test
    void returnsNoContentWithoutAnActiveIncident() throws Exception {
        when(incidentService.getActiveMission(7L)).thenReturn(Optional.empty());

        mockMvc.perform(get("/api/operators/me/mission").header("Authorization", bearer("operator")))
                .andExpect(status().isNoContent());
    }

    @Test
    void citizenGetsForbidden() throws Exception {
        mockMvc.perform(get("/api/operators/me/mission").header("Authorization", bearer("citizen")))
                .andExpect(status().isForbidden());
    }

    private String bearer(String role) {
        return "Bearer " + jwtService.generateToken(7L, role);
    }
}

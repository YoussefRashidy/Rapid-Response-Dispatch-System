package com.team.dispatch.admin;

import com.team.dispatch.auth.JwtService;
import com.team.dispatch.config.SecurityConfig;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.webmvc.test.autoconfigure.WebMvcTest;
import org.springframework.context.annotation.Import;
import org.springframework.test.context.TestPropertySource;
import org.springframework.test.context.bean.override.mockito.MockitoBean;
import org.springframework.test.web.servlet.MockMvc;

import java.util.List;

import static com.team.dispatch.admin.IntegrityCheckDtos.DoubleAssignmentRow;
import static com.team.dispatch.admin.IntegrityCheckDtos.IntegrityCheckResponse;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@WebMvcTest(IntegrityCheckController.class)
@Import({SecurityConfig.class, JwtService.class})
@TestPropertySource(properties = {
        "jwt.secret=test-only-secret-key-with-at-least-32-bytes",
        "jwt.expiration-hours=1"
})
class IntegrityCheckControllerTest {

    @Autowired
    private MockMvc mockMvc;

    @Autowired
    private JwtService jwtService;

    @MockitoBean
    private IntegrityCheckService integrityCheckService;

    @Test
    void adminGetsHealthyResponse() throws Exception {
        when(integrityCheckService.runChecks()).thenReturn(
                new IntegrityCheckResponse(true, List.of(), List.of(), List.of()));

        String adminToken = jwtService.generateToken(1L, "admin");

        mockMvc.perform(get("/api/admin/integrity-check")
                        .header("Authorization", "Bearer " + adminToken))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.healthy").value(true))
                .andExpect(jsonPath("$.doubleAssignments").isEmpty())
                .andExpect(jsonPath("$.busyOperatorsWithoutActiveIncident").isEmpty())
                .andExpect(jsonPath("$.activeIncidentsWithNonBusyOperator").isEmpty());
    }

    @Test
    void adminGetsUnhealthyResponseWithViolations() throws Exception {
        when(integrityCheckService.runChecks()).thenReturn(
                new IntegrityCheckResponse(
                        false,
                        List.of(new DoubleAssignmentRow(7L, 2, "10,11")),
                        List.of(),
                        List.of()));

        String adminToken = jwtService.generateToken(1L, "admin");

        mockMvc.perform(get("/api/admin/integrity-check")
                        .header("Authorization", "Bearer " + adminToken))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.healthy").value(false))
                .andExpect(jsonPath("$.doubleAssignments[0].operatorId").value(7))
                .andExpect(jsonPath("$.doubleAssignments[0].activeIncidentCount").value(2))
                .andExpect(jsonPath("$.doubleAssignments[0].incidentIds").value("10,11"));
    }

    @Test
    void citizenGetsForbidden() throws Exception {
        String citizenToken = jwtService.generateToken(2L, "citizen");

        mockMvc.perform(get("/api/admin/integrity-check")
                        .header("Authorization", "Bearer " + citizenToken))
                .andExpect(status().isForbidden());
    }

    @Test
    void unauthenticatedGetsUnauthorized() throws Exception {
        mockMvc.perform(get("/api/admin/integrity-check"))
                .andExpect(status().isUnauthorized());
    }
}

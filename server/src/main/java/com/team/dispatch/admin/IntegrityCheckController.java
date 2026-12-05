package com.team.dispatch.admin;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import static com.team.dispatch.admin.IntegrityCheckDtos.IntegrityCheckResponse;

@RestController
@RequestMapping("/api/admin")
public class IntegrityCheckController {

    private final IntegrityCheckService integrityCheckService;

    public IntegrityCheckController(IntegrityCheckService integrityCheckService) {
        this.integrityCheckService = integrityCheckService;
    }

    @GetMapping("/integrity-check")
    public IntegrityCheckResponse checkIntegrity() {
        return integrityCheckService.runChecks();
    }
}

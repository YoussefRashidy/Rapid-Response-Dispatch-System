package com.team.dispatch.operator;

import com.team.dispatch.operator.OperatorDtos.ArriveResponse;
import com.team.dispatch.operator.OperatorDtos.DutyOffResponse;
import com.team.dispatch.operator.OperatorDtos.DutyOnResponse;
import com.team.dispatch.operator.OperatorDtos.LocationRequest;
import com.team.dispatch.operator.OperatorDtos.LocationResponse;
import com.team.dispatch.operator.OperatorDtos.OperatorResponse;
import com.team.dispatch.operator.OperatorDtos.ResolveResponse;
import jakarta.validation.Valid;
import org.springframework.security.core.Authentication;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/api/operators/me")
public class OperatorController {

    private final OperatorService operatorService;

    public OperatorController(OperatorService operatorService) {
        this.operatorService = operatorService;
    }

    @GetMapping
    public OperatorResponse me(Authentication authentication) {
        return operatorService.getOperatorProfile(currentUserId(authentication));
    }

    @PostMapping("/duty/on")
    public DutyOnResponse goOnDuty(@Valid @RequestBody LocationRequest request, Authentication authentication) {
        return operatorService.goOnDuty(currentUserId(authentication), request);
    }

    @PostMapping("/duty/off")
    public DutyOffResponse goOffDuty(Authentication authentication) {
        return operatorService.goOffDuty(currentUserId(authentication));
    }

    @PostMapping("/location")
    public LocationResponse updateLocation(@Valid @RequestBody LocationRequest request, Authentication authentication) {
        return operatorService.updateLocation(currentUserId(authentication), request);
    }

    @PostMapping("/arrive")
    public ArriveResponse markArrived(Authentication authentication) {
        return operatorService.markArrived(currentUserId(authentication));
    }

    @PostMapping("/resolve")
    public ResolveResponse markResolved(Authentication authentication) {
        return operatorService.markResolved(currentUserId(authentication));
    }

    private static long currentUserId(Authentication authentication) {
        return (Long) authentication.getPrincipal();
    }
}
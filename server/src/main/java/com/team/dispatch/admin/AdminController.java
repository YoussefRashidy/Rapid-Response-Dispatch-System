package com.team.dispatch.admin;

import com.team.dispatch.operator.OperatorDtos.OperatorResponse;
import com.team.dispatch.operator.OperatorDtos.PromoteOperatorRequest;
import com.team.dispatch.operator.OperatorService;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

@RestController
@RequestMapping("/api/admin/operators")
public class AdminController {

    private final OperatorService operatorService;

    public AdminController(OperatorService operatorService) {
        this.operatorService = operatorService;
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    public OperatorResponse promote(@Valid @RequestBody PromoteOperatorRequest request) {
        return operatorService.promoteToOperator(request);
    }

    @GetMapping
    public List<OperatorResponse> getAll() {
        return operatorService.getAllOperators();
    }

    @GetMapping("/{id}")
    public OperatorResponse getById(@PathVariable long id) {
        return operatorService.getOperatorProfile(id);
    }
}
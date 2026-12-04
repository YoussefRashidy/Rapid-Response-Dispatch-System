package com.team.dispatch.assignment;

import com.team.dispatch.admin.SystemConfigDao;
import org.springframework.stereotype.Service;

import java.util.List;

import static com.team.dispatch.assignment.AssignmentDtos.*;

@Service
public class AssignmentService {
    private static final String CANDIDATE_LIMIT_KEY = "candidate_limit";
    private static final int DEFAULT_MAX_CANDIDATES = 5;

    private final AssignmentDao assignmentDao;
    private final SystemConfigDao systemConfigDao;

    public AssignmentService(AssignmentDao assignmentDao, SystemConfigDao systemConfigDao) {
        this.assignmentDao = assignmentDao;
        this.systemConfigDao = systemConfigDao;
    }

    public List<QueueItemResponse> getPendingQueue() {
        return assignmentDao.findPendingQueue();
    }

    public AssignmentResult triggerAssignment() {
        return assignmentDao.assignNextItem(systemConfigDao.getInt(CANDIDATE_LIMIT_KEY, DEFAULT_MAX_CANDIDATES));
    }
}

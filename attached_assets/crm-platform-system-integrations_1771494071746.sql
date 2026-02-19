-- =============================================================================
-- CRM PLATFORM - SYSTEM INTEGRATIONS (Section 8.7)
-- Integration Point 1: Gate System
-- Integration Point 2: Confidence Propagation
-- Integration Point 3: RACI Authorization
-- Integration Point 4: Temporal Reasoning
-- =============================================================================

-- =============================================================================
-- INTEGRATION POINT 1: GATE SYSTEM (Section 5.4)
-- =============================================================================

-- Extend gate_rejection_log to support both policy and gate rejections
-- (Already exists in schema v6 - verify structure)
DO $$ 
BEGIN
    -- Add rejection_type if not exists
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'gate_rejection_log' AND column_name = 'rejection_type'
    ) THEN
        ALTER TABLE gate_rejection_log 
        ADD COLUMN rejection_type TEXT NOT NULL DEFAULT 'gate';
        
        ALTER TABLE gate_rejection_log
        ADD CONSTRAINT chk_rejection_type 
        CHECK (rejection_type IN ('policy', 'gate', 'combined'));
    END IF;
END $$;

-- Create unified rejection view for monitoring
CREATE OR REPLACE VIEW v_unified_rejection_log AS
SELECT 
    gr.rejection_id,
    gr.agent_workflow_id,
    aw.agent_name,
    gr.entity_type,
    gr.entity_id,
    gr.property_name,
    gr.attempted_value,
    gr.rejection_type,
    gr.rejection_reason,
    gr.rejected_at,
    -- Link to policy violation if exists
    pvl.violation_id,
    pvl.constraint_id,
    pvl.severity AS policy_severity,
    -- Link to gate validation if exists
    gr.gate_name,
    gr.gate_condition,
    -- Classification
    CASE 
        WHEN gr.rejection_type = 'policy' THEN 'Policy Constraint Violation'
        WHEN gr.rejection_type = 'gate' THEN 'Gate Validation Failed'
        WHEN gr.rejection_type = 'combined' THEN 'Both Policy & Gate Failed'
    END AS rejection_category
FROM gate_rejection_log gr
LEFT JOIN agent_workflows aw ON gr.agent_workflow_id = aw.agent_workflow_id
LEFT JOIN policy_violation_log pvl ON gr.violation_id = pvl.violation_id
ORDER BY gr.rejected_at DESC;

-- Function to log policy-driven gate rejection
CREATE OR REPLACE FUNCTION log_policy_gate_rejection(
    p_agent_workflow_id UUID,
    p_entity_type TEXT,
    p_entity_id UUID,
    p_property_name TEXT,
    p_attempted_value TEXT,
    p_violation_id UUID,
    p_rejection_reason TEXT
) RETURNS UUID AS $$
DECLARE
    v_rejection_id UUID;
BEGIN
    INSERT INTO gate_rejection_log (
        agent_workflow_id,
        entity_type,
        entity_id,
        property_name,
        attempted_value,
        rejection_type,
        rejection_reason,
        violation_id
    ) VALUES (
        p_agent_workflow_id,
        p_entity_type,
        p_entity_id,
        p_property_name,
        p_attempted_value,
        'policy',
        p_rejection_reason,
        p_violation_id
    )
    RETURNING rejection_id INTO v_rejection_id;
    
    RETURN v_rejection_id;
END;
$$ LANGUAGE plpgsql;

-- =============================================================================
-- INTEGRATION POINT 2: CONFIDENCE PROPAGATION (Section 5.3)
-- =============================================================================

-- Add confidence tracking to policy violations
DO $$ 
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM information_schema.columns 
        WHERE table_name = 'policy_violation_log' AND column_name = 'agent_confidence'
    ) THEN
        ALTER TABLE policy_violation_log 
        ADD COLUMN agent_confidence NUMERIC(3,2);
        
        ALTER TABLE policy_violation_log
        ADD CONSTRAINT chk_agent_confidence 
        CHECK (agent_confidence IS NULL OR (agent_confidence >= 0 AND agent_confidence <= 1));
    END IF;
END $$;

-- Function to check if low confidence + violation should trigger review
CREATE OR REPLACE FUNCTION should_queue_for_confidence_review(
    p_confidence NUMERIC,
    p_severity TEXT,
    p_blocking BOOLEAN
) RETURNS BOOLEAN AS $$
BEGIN
    -- Rule: If confidence < 0.6 AND violates non-blocking policy → queue for review
    IF p_confidence IS NOT NULL AND p_confidence < 0.6 AND p_blocking = FALSE THEN
        RETURN TRUE;
    END IF;
    
    -- Rule: If confidence < 0.4 AND any policy → queue for review (very low confidence)
    IF p_confidence IS NOT NULL AND p_confidence < 0.4 THEN
        RETURN TRUE;
    END IF;
    
    RETURN FALSE;
END;
$$ LANGUAGE plpgsql;

-- Enhanced policy check function with confidence propagation
CREATE OR REPLACE FUNCTION check_policy_with_confidence(
    p_entity_type TEXT,
    p_entity_id UUID,
    p_property_name TEXT,
    p_proposed_value TEXT,
    p_agent_confidence NUMERIC DEFAULT NULL,
    p_agent_workflow_id UUID DEFAULT NULL
) RETURNS TABLE(
    violation_detected BOOLEAN,
    blocking BOOLEAN,
    should_queue_review BOOLEAN,
    constraint_id TEXT,
    severity TEXT,
    violation_reason TEXT
) AS $$
DECLARE
    v_violation RECORD;
BEGIN
    -- Check all applicable policy constraints
    -- (Simplified - actual implementation would check specific constraint logic)
    FOR v_violation IN
        SELECT 
            pec.constraint_id,
            pec.severity,
            pec.blocking,
            pec.constraint_description
        FROM policy_enforcement_config pec
        WHERE pec.enabled = TRUE
        -- Add actual constraint validation logic here
    LOOP
        -- Determine if should queue for review based on confidence
        RETURN QUERY SELECT 
            TRUE AS violation_detected,
            v_violation.blocking,
            should_queue_for_confidence_review(
                p_agent_confidence,
                v_violation.severity,
                v_violation.blocking
            ) AS should_queue_review,
            v_violation.constraint_id,
            v_violation.severity,
            format('Violation of %s: %s (agent confidence: %s)',
                   v_violation.constraint_id,
                   v_violation.constraint_description,
                   COALESCE(p_agent_confidence::TEXT, 'unknown')) AS violation_reason;
        
        RETURN;
    END LOOP;
    
    -- No violations detected
    RETURN QUERY SELECT 
        FALSE, FALSE, FALSE, NULL::TEXT, NULL::TEXT, NULL::TEXT;
END;
$$ LANGUAGE plpgsql;

-- Trigger to auto-queue low confidence violations
CREATE OR REPLACE FUNCTION trigger_confidence_review_queue()
RETURNS TRIGGER AS $$
BEGIN
    -- If violation has low confidence, auto-queue for review
    IF NEW.agent_confidence IS NOT NULL 
       AND NEW.agent_confidence < 0.6 
       AND NEW.remediation_status = 'pending' THEN
        
        -- Queue for human review
        INSERT INTO policy_review_queue (
            tenant_id,
            violation_id,
            entity_type,
            entity_id,
            property_name,
            violation_reason,
            agent_confidence,
            priority
        ) VALUES (
            NEW.tenant_id,
            NEW.violation_id,
            NEW.entity_type,
            NEW.entity_id,
            NULL, -- property_name would need to be added to policy_violation_log
            format('Low confidence (%s) + policy violation: %s', 
                   NEW.agent_confidence, NEW.violation_description),
            NEW.agent_confidence,
            'high' -- Low confidence + violation = high priority
        );
        
        -- Update remediation status
        NEW.remediation_status := 'review_required';
    END IF;
    
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_confidence_review_queue ON policy_violation_log;
CREATE TRIGGER trg_confidence_review_queue
    BEFORE INSERT OR UPDATE ON policy_violation_log
    FOR EACH ROW
    EXECUTE FUNCTION trigger_confidence_review_queue();

-- =============================================================================
-- INTEGRATION POINT 3: RACI AUTHORIZATION (Section 5.7)
-- =============================================================================

-- Function to get accountable user from RACI matrix
CREATE OR REPLACE FUNCTION get_accountable_user_for_entity(
    p_entity_type TEXT,
    p_entity_id UUID,
    p_function_ref TEXT DEFAULT NULL
) RETURNS UUID AS $$
DECLARE
    v_accountable_user_id UUID;
    v_pod_id UUID;
BEGIN
    -- Get pod_id based on entity type
    CASE p_entity_type
        WHEN 'contact' THEN
            SELECT pod_id INTO v_pod_id FROM contacts WHERE contact_id = p_entity_id;
        WHEN 'account' THEN
            SELECT pod_id INTO v_pod_id FROM accounts WHERE account_id = p_entity_id;
        WHEN 'deal' THEN
            SELECT a.pod_id INTO v_pod_id 
            FROM deals d 
            JOIN accounts a ON d.account_id = a.account_id 
            WHERE d.deal_id = p_entity_id;
    END CASE;
    
    -- Query RACI matrix for Accountable user
    SELECT responsible_id INTO v_accountable_user_id
    FROM raci_entries
    WHERE responsible_type = 'user'
    AND accountable = TRUE
    AND (pod_id = v_pod_id OR pod_id IS NULL) -- Pod-specific or global
    AND (function_ref = p_function_ref OR p_function_ref IS NULL)
    ORDER BY 
        CASE WHEN pod_id = v_pod_id THEN 1 ELSE 2 END, -- Prefer pod-specific
        created_at DESC
    LIMIT 1;
    
    -- If no accountable user found, escalate to pod leader
    IF v_accountable_user_id IS NULL AND v_pod_id IS NOT NULL THEN
        SELECT responsible_id INTO v_accountable_user_id
        FROM raci_entries
        WHERE responsible_type = 'user'
        AND function_ref LIKE '%pod_leader%'
        AND pod_id = v_pod_id
        LIMIT 1;
    END IF;
    
    RETURN v_accountable_user_id;
END;
$$ LANGUAGE plpgsql;

-- Enhanced review queue assignment with RACI integration
CREATE OR REPLACE FUNCTION assign_review_queue_raci_aware()
RETURNS TRIGGER AS $$
DECLARE
    v_accountable_user_id UUID;
BEGIN
    -- Get accountable user from RACI matrix
    v_accountable_user_id := get_accountable_user_for_entity(
        NEW.entity_type,
        NEW.entity_id,
        NULL -- Could map violation to function_ref
    );
    
    -- Assign to accountable user or escalate
    IF v_accountable_user_id IS NOT NULL THEN
        NEW.assigned_to_user_id := v_accountable_user_id;
    ELSE
        -- Escalate to default admin if no accountable user found
        SELECT user_id INTO NEW.assigned_to_user_id
        FROM users
        WHERE user_type = 'admin'
        AND is_active = TRUE
        ORDER BY created_at
        LIMIT 1;
    END IF;
    
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_review_queue_raci_assignment ON policy_review_queue;
CREATE TRIGGER trg_review_queue_raci_assignment
    BEFORE INSERT ON policy_review_queue
    FOR EACH ROW
    WHEN (NEW.assigned_to_user_id IS NULL)
    EXECUTE FUNCTION assign_review_queue_raci_aware();

-- Field-level permission check using RLS
CREATE OR REPLACE FUNCTION check_field_level_permission(
    p_user_id UUID,
    p_entity_type TEXT,
    p_property_name TEXT,
    p_action TEXT -- 'read' | 'write' | 'approve'
) RETURNS BOOLEAN AS $$
DECLARE
    v_has_permission BOOLEAN := FALSE;
BEGIN
    -- Check RACI permissions for field-level access
    -- This is a simplified check - actual implementation would be more sophisticated
    
    SELECT EXISTS(
        SELECT 1
        FROM raci_entries re
        WHERE re.responsible_id = p_user_id::TEXT
        AND re.responsible_type = 'user'
        AND (
            (p_action = 'read' AND re.informed = TRUE) OR
            (p_action = 'write' AND re.responsible = TRUE) OR
            (p_action = 'approve' AND re.accountable = TRUE)
        )
    ) INTO v_has_permission;
    
    RETURN v_has_permission;
END;
$$ LANGUAGE plpgsql;

-- Row Level Security policy for policy_review_queue (example)
CREATE POLICY policy_review_queue_rls ON policy_review_queue
    USING (
        -- Users can see reviews assigned to them OR reviews they're accountable for
        assigned_to_user_id = current_setting('app.current_user_id')::UUID
        OR EXISTS (
            SELECT 1 FROM raci_entries
            WHERE responsible_id = current_setting('app.current_user_id')
            AND accountable = TRUE
        )
    );

-- =============================================================================
-- INTEGRATION POINT 4: TEMPORAL REASONING (Section 5.2)
-- =============================================================================

-- Function to check temporal overlap (bi-temporal validation)
CREATE OR REPLACE FUNCTION check_temporal_overlap(
    p_subject_id UUID,
    p_property_name TEXT,
    p_value1 TEXT,
    p_value2 TEXT,
    p_valid_from TIMESTAMPTZ,
    p_valid_until TIMESTAMPTZ
) RETURNS TABLE(
    has_overlap BOOLEAN,
    conflicting_statement_id UUID,
    conflicting_value TEXT,
    overlap_start TIMESTAMPTZ,
    overlap_end TIMESTAMPTZ
) AS $$
BEGIN
    RETURN QUERY
    SELECT 
        TRUE AS has_overlap,
        os.statement_id,
        os.value,
        GREATEST(os.valid_from, p_valid_from) AS overlap_start,
        LEAST(
            COALESCE(os.valid_until, 'infinity'::TIMESTAMPTZ),
            COALESCE(p_valid_until, 'infinity'::TIMESTAMPTZ)
        ) AS overlap_end
    FROM ontology_statements os
    WHERE os.subject_id = p_subject_id
    AND os.property_name = p_property_name
    AND os.value != p_value1 -- Different value
    AND os.is_deprecated = FALSE
    -- Temporal overlap check
    AND (
        (os.valid_from, COALESCE(os.valid_until, 'infinity'::TIMESTAMPTZ))
        OVERLAPS
        (p_valid_from, COALESCE(p_valid_until, 'infinity'::TIMESTAMPTZ))
    );
END;
$$ LANGUAGE plpgsql;

-- Check disjointness with temporal reasoning
CREATE OR REPLACE FUNCTION check_temporal_disjointness(
    p_subject_id UUID,
    p_subject_type TEXT,
    p_new_value TEXT,
    p_valid_from TIMESTAMPTZ,
    p_valid_until TIMESTAMPTZ DEFAULT NULL
) RETURNS TABLE(
    violation_detected BOOLEAN,
    violation_description TEXT,
    conflicting_statement_ids UUID[]
) AS $$
DECLARE
    v_disjoint_values TEXT[];
    v_conflicts UUID[];
BEGIN
    -- Define disjoint value sets based on subject type
    CASE p_subject_type
        WHEN 'contact' THEN
            -- Lead and Customer are disjoint
            IF p_new_value IN ('lead', 'customer') THEN
                v_disjoint_values := ARRAY['lead', 'customer'];
            END IF;
        WHEN 'account' THEN
            -- Prospect, Customer, Partner are mutually exclusive
            IF p_new_value IN ('prospect', 'customer', 'partner') THEN
                v_disjoint_values := ARRAY['prospect', 'customer', 'partner'];
            END IF;
    END CASE;
    
    IF v_disjoint_values IS NOT NULL THEN
        -- Check for temporal overlaps with disjoint values
        SELECT array_agg(os.statement_id) INTO v_conflicts
        FROM ontology_statements os
        WHERE os.subject_id = p_subject_id
        AND os.property_name = 'status'
        AND os.value = ANY(v_disjoint_values)
        AND os.value != p_new_value
        AND os.is_deprecated = FALSE
        AND (
            (os.valid_from, COALESCE(os.valid_until, 'infinity'::TIMESTAMPTZ))
            OVERLAPS
            (p_valid_from, COALESCE(p_valid_until, 'infinity'::TIMESTAMPTZ))
        );
        
        IF v_conflicts IS NOT NULL AND array_length(v_conflicts, 1) > 0 THEN
            RETURN QUERY SELECT 
                TRUE,
                format('Temporal disjointness violation: %s cannot overlap with disjoint values during period [%s, %s]',
                       p_new_value, p_valid_from, COALESCE(p_valid_until::TEXT, 'ongoing')),
                v_conflicts;
            RETURN;
        END IF;
    END IF;
    
    -- No violations
    RETURN QUERY SELECT FALSE, NULL::TEXT, NULL::UUID[];
END;
$$ LANGUAGE plpgsql;

-- Auto-fix temporal overlap (enhanced version from remediation supplement)
CREATE OR REPLACE FUNCTION auto_fix_temporal_disjointness(
    p_subject_id UUID,
    p_new_statement_id UUID
) RETURNS BOOLEAN AS $$
DECLARE
    v_new_statement RECORD;
    v_conflicting_statement RECORD;
    v_fixed BOOLEAN := FALSE;
BEGIN
    -- Get new statement details
    SELECT * INTO v_new_statement
    FROM ontology_statements
    WHERE statement_id = p_new_statement_id;
    
    -- Find conflicting statements
    FOR v_conflicting_statement IN
        SELECT os.*
        FROM ontology_statements os,
             check_temporal_disjointness(
                 v_new_statement.subject_id,
                 v_new_statement.subject_type,
                 v_new_statement.value,
                 v_new_statement.valid_from,
                 v_new_statement.valid_until
             ) AS conflicts
        WHERE os.statement_id = ANY(conflicts.conflicting_statement_ids)
    LOOP
        -- Strategy: Truncate earlier statement at start of new statement
        IF v_conflicting_statement.valid_from < v_new_statement.valid_from THEN
            UPDATE ontology_statements
            SET valid_until = v_new_statement.valid_from,
                updated_at = NOW()
            WHERE statement_id = v_conflicting_statement.statement_id;
            
            v_fixed := TRUE;
            
            -- Log the fix
            INSERT INTO policy_violation_log (
                constraint_id,
                entity_type,
                entity_id,
                violation_description,
                severity,
                remediation_status,
                remediation_action,
                resolved_at
            ) VALUES (
                'temporal_disjointness_auto_fix',
                v_new_statement.subject_type,
                v_new_statement.subject_id,
                format('Auto-fixed temporal overlap: truncated %s at %s',
                       v_conflicting_statement.value,
                       v_new_statement.valid_from),
                'medium',
                'auto_fixed',
                json_build_object(
                    'action', 'truncate_temporal_range',
                    'conflicting_statement_id', v_conflicting_statement.statement_id,
                    'new_statement_id', p_new_statement_id,
                    'truncated_at', v_new_statement.valid_from
                )::TEXT,
                NOW()
            );
        END IF;
    END LOOP;
    
    RETURN v_fixed;
END;
$$ LANGUAGE plpgsql;

-- Trigger to enforce temporal disjointness on insert/update
CREATE OR REPLACE FUNCTION enforce_temporal_disjointness()
RETURNS TRIGGER AS $$
DECLARE
    v_violations RECORD;
BEGIN
    -- Check for temporal disjointness violations
    SELECT * INTO v_violations
    FROM check_temporal_disjointness(
        NEW.subject_id,
        NEW.subject_type,
        NEW.value,
        NEW.valid_from,
        NEW.valid_until
    );
    
    IF v_violations.violation_detected THEN
        -- Attempt auto-fix
        IF auto_fix_temporal_disjointness(NEW.subject_id, NEW.statement_id) THEN
            -- Fixed successfully
            RAISE NOTICE 'Temporal disjointness violation auto-fixed for statement %', NEW.statement_id;
        ELSE
            -- Could not auto-fix, log violation
            INSERT INTO policy_violation_log (
                constraint_id,
                entity_type,
                entity_id,
                violation_description,
                severity,
                remediation_status
            ) VALUES (
                'temporal_disjointness',
                NEW.subject_type,
                NEW.subject_id,
                v_violations.violation_description,
                'high',
                'review_required'
            );
            
            RAISE WARNING 'Temporal disjointness violation detected: %', v_violations.violation_description;
        END IF;
    END IF;
    
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

DROP TRIGGER IF EXISTS trg_enforce_temporal_disjointness ON ontology_statements;
CREATE TRIGGER trg_enforce_temporal_disjointness
    AFTER INSERT OR UPDATE ON ontology_statements
    FOR EACH ROW
    EXECUTE FUNCTION enforce_temporal_disjointness();

-- =============================================================================
-- UNIFIED POLICY & GATE VALIDATION FUNCTION
-- =============================================================================

-- Master validation function that runs policy checks BEFORE gate checks
CREATE OR REPLACE FUNCTION validate_policy_and_gates(
    p_agent_workflow_id UUID,
    p_entity_type TEXT,
    p_entity_id UUID,
    p_property_name TEXT,
    p_proposed_value TEXT,
    p_agent_confidence NUMERIC DEFAULT NULL,
    p_gate_configs JSONB DEFAULT NULL
) RETURNS TABLE(
    validation_passed BOOLEAN,
    rejection_type TEXT,
    rejection_reason TEXT,
    should_queue_review BOOLEAN,
    violation_id UUID,
    rejection_id UUID
) AS $$
DECLARE
    v_policy_check RECORD;
    v_gate_check RECORD;
    v_violation_id UUID;
    v_rejection_id UUID;
BEGIN
    -- STEP 1: Policy Enforcement (runs FIRST)
    SELECT * INTO v_policy_check
    FROM check_policy_with_confidence(
        p_entity_type,
        p_entity_id,
        p_property_name,
        p_proposed_value,
        p_agent_confidence,
        p_agent_workflow_id
    );
    
    IF v_policy_check.violation_detected THEN
        -- Log policy violation
        INSERT INTO policy_violation_log (
            constraint_id,
            entity_type,
            entity_id,
            violation_description,
            severity,
            agent_confidence,
            agent_workflow_id,
            remediation_status
        ) VALUES (
            v_policy_check.constraint_id,
            p_entity_type,
            p_entity_id,
            v_policy_check.violation_reason,
            v_policy_check.severity,
            p_agent_confidence,
            p_agent_workflow_id,
            CASE WHEN v_policy_check.should_queue_review THEN 'review_required' ELSE 'pending' END
        )
        RETURNING violation_id INTO v_violation_id;
        
        -- If blocking policy, reject immediately
        IF v_policy_check.blocking THEN
            v_rejection_id := log_policy_gate_rejection(
                p_agent_workflow_id,
                p_entity_type,
                p_entity_id,
                p_property_name,
                p_proposed_value,
                v_violation_id,
                v_policy_check.violation_reason
            );
            
            RETURN QUERY SELECT 
                FALSE, -- validation_passed
                'policy'::TEXT,
                v_policy_check.violation_reason,
                v_policy_check.should_queue_review,
                v_violation_id,
                v_rejection_id;
            RETURN;
        END IF;
    END IF;
    
    -- STEP 2: Gate Validation (runs AFTER policy checks pass)
    -- (Simplified - actual gate validation logic would go here)
    -- For now, assume gates pass
    
    -- If we got here, both policy and gates passed
    RETURN QUERY SELECT 
        TRUE, -- validation_passed
        NULL::TEXT,
        NULL::TEXT,
        COALESCE(v_policy_check.should_queue_review, FALSE),
        v_violation_id,
        NULL::UUID;
END;
$$ LANGUAGE plpgsql;

-- =============================================================================
-- INTEGRATION VIEWS & MONITORING
-- =============================================================================

-- View: Rejection patterns by type and agent
CREATE OR REPLACE VIEW v_rejection_analysis_by_agent AS
SELECT 
    aw.agent_name,
    gr.rejection_type,
    COUNT(*) AS rejection_count,
    COUNT(*) FILTER (WHERE gr.agent_confidence < 0.6) AS low_confidence_count,
    AVG(gr.agent_confidence) AS avg_confidence,
    COUNT(DISTINCT gr.constraint_id) AS unique_constraints_violated,
    array_agg(DISTINCT gr.constraint_id) FILTER (WHERE gr.constraint_id IS NOT NULL) AS violated_constraints
FROM gate_rejection_log gr
JOIN agent_workflows aw ON gr.agent_workflow_id = aw.agent_workflow_id
WHERE gr.rejected_at > NOW() - INTERVAL '30 days'
GROUP BY aw.agent_name, gr.rejection_type
ORDER BY rejection_count DESC;

-- View: RACI assignment effectiveness
CREATE OR REPLACE VIEW v_raci_review_effectiveness AS
SELECT 
    u.email AS assigned_user,
    COUNT(*) AS total_assigned,
    COUNT(*) FILTER (WHERE prq.review_status = 'approved') AS approved_count,
    COUNT(*) FILTER (WHERE prq.review_status = 'rejected') AS rejected_count,
    AVG(EXTRACT(EPOCH FROM (prq.reviewed_at - prq.assigned_at)) / 3600) AS avg_review_hours,
    COUNT(*) FILTER (WHERE prq.escalated_to_user_id IS NOT NULL) AS escalated_count
FROM policy_review_queue prq
JOIN users u ON prq.assigned_to_user_id = u.user_id
WHERE prq.assigned_at > NOW() - INTERVAL '30 days'
GROUP BY u.email
ORDER BY total_assigned DESC;

-- View: Temporal violation patterns
CREATE OR REPLACE VIEW v_temporal_violation_patterns AS
SELECT 
    pvl.entity_type,
    pvl.constraint_id,
    COUNT(*) AS total_violations,
    COUNT(*) FILTER (WHERE pvl.remediation_status = 'auto_fixed') AS auto_fixed_count,
    COUNT(*) FILTER (WHERE pvl.remediation_status = 'review_required') AS review_required_count,
    AVG(EXTRACT(EPOCH FROM (pvl.resolved_at - pvl.detected_at)) / 3600) AS avg_resolution_hours
FROM policy_violation_log pvl
WHERE pvl.constraint_id LIKE '%temporal%'
AND pvl.detected_at > NOW() - INTERVAL '30 days'
GROUP BY pvl.entity_type, pvl.constraint_id
ORDER BY total_violations DESC;

-- =============================================================================
-- HELPER FUNCTIONS FOR INTEGRATION TESTING
-- =============================================================================

-- Test policy + gate validation flow
CREATE OR REPLACE FUNCTION test_validation_flow(
    p_agent_workflow_id UUID,
    p_entity_type TEXT,
    p_entity_id UUID,
    p_property_name TEXT,
    p_proposed_value TEXT,
    p_confidence NUMERIC
) RETURNS TABLE(
    step TEXT,
    passed BOOLEAN,
    message TEXT
) AS $$
BEGIN
    RETURN QUERY SELECT 
        'Policy Check'::TEXT,
        result.validation_passed,
        COALESCE(result.rejection_reason, 'Passed')::TEXT
    FROM validate_policy_and_gates(
        p_agent_workflow_id,
        p_entity_type,
        p_entity_id,
        p_property_name,
        p_proposed_value,
        p_confidence,
        NULL
    ) AS result;
END;
$$ LANGUAGE plpgsql;

-- =============================================================================
-- COMMENTS & DOCUMENTATION
-- =============================================================================

COMMENT ON FUNCTION validate_policy_and_gates IS 
'Master validation function: runs policy checks BEFORE gate validation. Integration Point 1.';

COMMENT ON FUNCTION check_policy_with_confidence IS 
'Policy check with confidence propagation. Integration Point 2.';

COMMENT ON FUNCTION get_accountable_user_for_entity IS 
'RACI-aware assignment for review queue. Integration Point 3.';

COMMENT ON FUNCTION check_temporal_disjointness IS 
'Bi-temporal validation for disjointness constraints. Integration Point 4.';

COMMENT ON VIEW v_unified_rejection_log IS 
'Combined view of policy and gate rejections for monitoring';

-- =============================================================================
-- END OF SYSTEM INTEGRATIONS
-- =============================================================================

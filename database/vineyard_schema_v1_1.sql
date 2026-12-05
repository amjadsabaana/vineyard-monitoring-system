-- Smart AIoT System for Grape Vineyard Monitoring and Disease Management
-- Schema V1.1 | MySQL 8.0.16+ | 13 tables | Online-only monitoring
-- Fresh database only. No DROP statements, credentials or sample production accounts.
-- Use UTC for all application timestamps and every database connection.
CREATE DATABASE IF NOT EXISTS vineyard_monitoring
    CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
USE vineyard_monitoring;
SET time_zone = '+00:00';

-- 01: Fixed accounts (seed the two accounts securely from application code).
CREATE TABLE users (
    id INT AUTO_INCREMENT PRIMARY KEY,
    username VARCHAR(50) NOT NULL UNIQUE,
    full_name VARCHAR(100) NOT NULL,
    password_hash VARCHAR(255) NOT NULL,
    role ENUM('FARMER','ADMIN') NOT NULL UNIQUE,
    must_change_password BOOLEAN NOT NULL DEFAULT FALSE,
    token_version INT NOT NULL DEFAULT 0,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    -- One active push destination per fixed account; nullable when disabled.
    push_token VARCHAR(512) NULL
) ENGINE=InnoDB;

-- 11: One registered edge device; desired and acknowledged configurations.
CREATE TABLE devices (
    id INT AUTO_INCREMENT PRIMARY KEY,
    device_code VARCHAR(50) NOT NULL UNIQUE,
    device_name VARCHAR(100) NOT NULL,
    api_key_hash VARCHAR(255) NOT NULL,
    last_seen_at DATETIME NULL,
    health_reported_at DATETIME NULL,
    connection_state ENUM('UNKNOWN','ONLINE','OFFLINE') NOT NULL DEFAULT 'UNKNOWN',
    dht22_status ENUM('UNKNOWN','OK','ERROR') NOT NULL DEFAULT 'UNKNOWN',
    soil_sensor_status ENUM('UNKNOWN','OK','ERROR') NOT NULL DEFAULT 'UNKNOWN',
    npk_sensor_status ENUM('UNKNOWN','OK','ERROR') NOT NULL DEFAULT 'UNKNOWN',
    camera_status ENUM('UNKNOWN','OK','ERROR') NOT NULL DEFAULT 'UNKNOWN',
    ai_status ENUM('UNKNOWN','OK','ERROR') NOT NULL DEFAULT 'UNKNOWN',
    model_version VARCHAR(50) NULL,
    last_capture_at DATETIME NULL,
    last_inference_at DATETIME NULL,
    cpu_usage_pct DECIMAL(5,2) NULL,
    ram_usage_pct DECIMAL(5,2) NULL,
    cpu_temperature_c DECIMAL(6,2) NULL,
    storage_used_bytes BIGINT UNSIGNED NULL,
    storage_total_bytes BIGINT UNSIGNED NULL,
    uptime_seconds BIGINT UNSIGNED NULL,
    throttling_flags INT UNSIGNED NULL,
    boot_id CHAR(36) NULL,
    sensor_interval_minutes INT UNSIGNED NOT NULL DEFAULT 5,
    capture_interval_minutes INT UNSIGNED NOT NULL DEFAULT 60,
    config_version INT UNSIGNED NOT NULL DEFAULT 1,
    applied_config_version INT UNSIGNED NULL,
    applied_sensor_interval_minutes INT UNSIGNED NULL,
    applied_capture_interval_minutes INT UNSIGNED NULL,
    config_status ENUM('PENDING','APPLIED','FAILED') NOT NULL DEFAULT 'PENDING',
    config_error VARCHAR(255) NULL,
    config_updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CHECK (sensor_interval_minutes > 0 AND capture_interval_minutes > 0),
    CHECK (cpu_usage_pct BETWEEN 0 AND 100),
    CHECK (ram_usage_pct BETWEEN 0 AND 100)
) ENGINE=InnoDB;

-- 02: One record per sampling cycle; no offline backlog.
-- Soil moisture percent is a relative index until calibrated. NPK units are
-- fixed by the selected sensor specification before production ingestion.
CREATE TABLE sensor_readings (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    device_id INT NOT NULL,
    sample_uuid CHAR(36) NOT NULL UNIQUE,
    temperature DECIMAL(5,2) NULL,
    humidity DECIMAL(5,2) NULL,
    soil_moisture DECIMAL(5,2) NULL,
    nitrogen DECIMAL(10,2) NULL,
    phosphorus DECIMAL(10,2) NULL,
    potassium DECIMAL(10,2) NULL,
    temperature_status ENUM('VALID','INVALID','UNAVAILABLE') NOT NULL,
    humidity_status ENUM('VALID','INVALID','UNAVAILABLE') NOT NULL,
    soil_moisture_status ENUM('VALID','INVALID','UNAVAILABLE') NOT NULL,
    nitrogen_status ENUM('VALID','INVALID','UNAVAILABLE') NOT NULL,
    phosphorus_status ENUM('VALID','INVALID','UNAVAILABLE') NOT NULL,
    potassium_status ENUM('VALID','INVALID','UNAVAILABLE') NOT NULL,
    measured_at DATETIME NOT NULL,
    received_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (device_id) REFERENCES devices(id),
    INDEX idx_device_time (device_id, measured_at),
    CHECK ((temperature_status = 'VALID' AND temperature IS NOT NULL) OR (temperature_status <> 'VALID' AND temperature IS NULL)),
    CHECK ((humidity_status = 'VALID' AND humidity IS NOT NULL) OR (humidity_status <> 'VALID' AND humidity IS NULL)),
    CHECK ((soil_moisture_status = 'VALID' AND soil_moisture IS NOT NULL) OR (soil_moisture_status <> 'VALID' AND soil_moisture IS NULL)),
    CHECK ((nitrogen_status = 'VALID' AND nitrogen IS NOT NULL) OR (nitrogen_status <> 'VALID' AND nitrogen IS NULL)),
    CHECK ((phosphorus_status = 'VALID' AND phosphorus IS NOT NULL) OR (phosphorus_status <> 'VALID' AND phosphorus IS NULL)),
    CHECK ((potassium_status = 'VALID' AND potassium IS NOT NULL) OR (potassium_status <> 'VALID' AND potassium IS NULL))
) ENGINE=InnoDB;

-- 03: Manual cloud jobs + automatic edge results in the same table.
-- All scores/thresholds use 0..1, never disease severity. Image files are private.
CREATE TABLE ai_analyses (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    analysis_uuid CHAR(36) NOT NULL UNIQUE,
    device_id INT NOT NULL,
    submitted_by INT NULL,
    source ENUM('AUTO','MANUAL') NOT NULL,
    job_status ENUM('PENDING','PROCESSING','COMPLETED','FAILED') NOT NULL DEFAULT 'PENDING',
    result_status ENUM('ACCEPTED','UNCERTAIN') NULL,
    predicted_class ENUM('HEALTHY','POWDERY_MILDEW','DOWNY_MILDEW') NULL,
    confidence DECIMAL(7,6) NULL,
    healthy_score DECIMAL(7,6) NULL,
    powdery_score DECIMAL(7,6) NULL,
    downy_score DECIMAL(7,6) NULL,
    confidence_threshold DECIMAL(7,6) NULL,
    model_version VARCHAR(50) NULL,
    inference_ms INT UNSIGNED NULL,
    image_path VARCHAR(512) NULL,
    image_sha256 CHAR(64) NULL,
    image_expires_at DATETIME NULL,
    quality_status ENUM('NOT_CHECKED','PASSED','REJECTED') NOT NULL DEFAULT 'NOT_CHECKED',
    error_code VARCHAR(80) NULL,
    captured_at DATETIME NULL,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    claimed_at DATETIME NULL,
    claim_expires_at DATETIME NULL,
    analyzed_at DATETIME NULL,
    finished_at DATETIME NULL,
    case_id BIGINT NULL,
    followup_id BIGINT NULL,
    FOREIGN KEY (device_id) REFERENCES devices(id),
    FOREIGN KEY (submitted_by) REFERENCES users(id),
    INDEX idx_ai_jobs (device_id, job_status, created_at),
    INDEX idx_ai_history (created_at),
    CHECK (confidence BETWEEN 0 AND 1),
    CHECK (healthy_score BETWEEN 0 AND 1),
    CHECK (powdery_score BETWEEN 0 AND 1),
    CHECK (downy_score BETWEEN 0 AND 1),
    CHECK (confidence_threshold BETWEEN 0 AND 1),
    CHECK ((source = 'MANUAL' AND submitted_by IS NOT NULL) OR source = 'AUTO'),
    CHECK (job_status <> 'COMPLETED' OR (result_status IS NOT NULL AND predicted_class IS NOT NULL AND confidence IS NOT NULL AND model_version IS NOT NULL AND analyzed_at IS NOT NULL))
) ENGINE=InnoDB;

-- 04: Vineyard-level cases, not plant IDs. Origin is immutable.
CREATE TABLE disease_cases (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    origin_analysis_id BIGINT NOT NULL UNIQUE,
    disease_type ENUM('POWDERY_MILDEW','DOWNY_MILDEW') NOT NULL,
    status ENUM('PENDING_CONFIRMATION','AWAITING_TREATMENT','UNDER_MONITORING','FOLLOW_UP_REQUIRED','AWAITING_RECOVERY_CONFIRMATION','RECOVERED','REJECTED','MERGED') NOT NULL DEFAULT 'PENDING_CONFIRMATION',
    merged_into_case_id BIGINT NULL,
    confirmed_by INT NULL,
    confirmed_at DATETIME NULL,
    closed_at DATETIME NULL,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    updated_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP ON UPDATE CURRENT_TIMESTAMP,
    FOREIGN KEY (origin_analysis_id) REFERENCES ai_analyses(id),
    FOREIGN KEY (merged_into_case_id) REFERENCES disease_cases(id),
    FOREIGN KEY (confirmed_by) REFERENCES users(id),
    INDEX idx_case_status (status, created_at)
) ENGINE=InnoDB;

-- 05: Case-specific event history, not a general administrative audit log.
CREATE TABLE disease_case_events (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    case_id BIGINT NOT NULL,
    actor_user_id INT NULL,
    analysis_id BIGINT NULL,
    event_type VARCHAR(50) NOT NULL,
    from_status VARCHAR(40) NULL,
    to_status VARCHAR(40) NULL,
    details JSON NULL,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (case_id) REFERENCES disease_cases(id),
    FOREIGN KEY (actor_user_id) REFERENCES users(id),
    FOREIGN KEY (analysis_id) REFERENCES ai_analyses(id),
    INDEX idx_case_events (case_id, created_at, id)
) ENGINE=InnoDB;

-- 08: A single calculation per environmental sample. NULL means unavailable.
-- Nutrient outputs remain NULL until sensor reliability is independently verified.
CREATE TABLE dss_results (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    sensor_reading_id BIGINT NOT NULL UNIQUE,
    rules_version VARCHAR(50) NOT NULL,
    irrigation_score DECIMAL(5,2) NULL,
    irrigation_level ENUM('LOW','MEDIUM','HIGH') NULL,
    irrigation_advice TEXT NULL,
    disease_risk_score DECIMAL(5,2) NULL,
    disease_risk_level ENUM('LOW','MEDIUM','HIGH') NULL,
    disease_risk_advice TEXT NULL,
    nitrogen_status ENUM('LOW','NORMAL','HIGH') NULL,
    phosphorus_status ENUM('LOW','NORMAL','HIGH') NULL,
    potassium_status ENUM('LOW','NORMAL','HIGH') NULL,
    nutrient_advice TEXT NULL,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (sensor_reading_id) REFERENCES sensor_readings(id),
    CHECK (irrigation_score BETWEEN 0 AND 100),
    CHECK (disease_risk_score BETWEEN 0 AND 100)
) ENGINE=InnoDB;

-- 06: Each treatment recommendation retains its own confirmation.
CREATE TABLE treatment_recommendations (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    case_id BIGINT NOT NULL,
    source_analysis_id BIGINT NULL,
    dss_result_id BIGINT NULL,
    recommendation TEXT NOT NULL,
    rules_version VARCHAR(50) NOT NULL,
    status ENUM('PENDING','CONFIRMED','SUPERSEDED','CANCELLED') NOT NULL DEFAULT 'PENDING',
    confirmed_by INT NULL,
    confirmed_at DATETIME NULL,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (case_id) REFERENCES disease_cases(id),
    FOREIGN KEY (source_analysis_id) REFERENCES ai_analyses(id),
    FOREIGN KEY (dss_result_id) REFERENCES dss_results(id),
    FOREIGN KEY (confirmed_by) REFERENCES users(id),
    INDEX idx_treatment_case (case_id, created_at),
    CHECK (status <> 'CONFIRMED' OR (confirmed_by IS NOT NULL AND confirmed_at IS NOT NULL))
) ENGINE=InnoDB;

-- 07: Scheduled follow-ups. Multiple attempts can link to the same follow-up.
CREATE TABLE disease_followups (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    case_id BIGINT NOT NULL,
    treatment_id BIGINT NULL,
    scheduled_for DATETIME NOT NULL,
    status ENUM('SCHEDULED','DUE','COMPLETED','CANCELLED') NOT NULL DEFAULT 'SCHEDULED',
    completed_at DATETIME NULL,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (case_id) REFERENCES disease_cases(id),
    FOREIGN KEY (treatment_id) REFERENCES treatment_recommendations(id),
    INDEX idx_followup_due (status, scheduled_for),
    INDEX idx_followup_case (case_id, scheduled_for),
    UNIQUE KEY uq_followup_case (id, case_id)
) ENGINE=InnoDB;

-- Resolve the circular origin/case references after both entities exist.
ALTER TABLE ai_analyses
    ADD CONSTRAINT fk_analysis_case FOREIGN KEY (case_id) REFERENCES disease_cases(id),
    ADD CONSTRAINT fk_analysis_followup_case FOREIGN KEY (followup_id, case_id)
        REFERENCES disease_followups(id, case_id),
    ADD CONSTRAINT chk_followup_has_case CHECK (followup_id IS NULL OR case_id IS NOT NULL);

-- 09: Manual irrigation confirmation and evaluation; no actuator control.
CREATE TABLE irrigation_sessions (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    dss_result_id BIGINT NOT NULL UNIQUE,
    confirmed_by INT NULL,
    confirmed_at DATETIME NULL,
    pre_reading_id BIGINT NULL,
    evaluation_reading_id BIGINT NULL,
    status ENUM('AWAITING_ACTION','UNDER_MONITORING','NEEDS_ATTENTION','COMPLETED','CANCELLED') NOT NULL DEFAULT 'AWAITING_ACTION',
    evaluate_after DATETIME NULL,
    evaluated_at DATETIME NULL,
    evaluation_note TEXT NULL,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    closed_at DATETIME NULL,
    FOREIGN KEY (dss_result_id) REFERENCES dss_results(id),
    FOREIGN KEY (confirmed_by) REFERENCES users(id),
    FOREIGN KEY (pre_reading_id) REFERENCES sensor_readings(id),
    FOREIGN KEY (evaluation_reading_id) REFERENCES sensor_readings(id),
    INDEX idx_irrigation_status (status, evaluate_after)
) ENGINE=InnoDB;

-- 12: Technical error episodes, with local detailed logs separately.
-- No replay of offline monitoring records; current faults can be reported on reconnect.
CREATE TABLE device_errors (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    error_uuid CHAR(36) NOT NULL UNIQUE,
    device_id INT NOT NULL,
    component VARCHAR(50) NOT NULL,
    error_code VARCHAR(80) NOT NULL,
    message VARCHAR(500) NOT NULL,
    status ENUM('ACTIVE','RESOLVED') NOT NULL DEFAULT 'ACTIVE',
    first_seen_at DATETIME NOT NULL,
    last_seen_at DATETIME NOT NULL,
    resolved_at DATETIME NULL,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (device_id) REFERENCES devices(id),
    INDEX idx_error_status (device_id, status, component, error_code)
) ENGINE=InnoDB;

-- 13: Allowlisted remote restart/reboot commands only.
-- UNKNOWN is used when an execution outcome cannot safely be confirmed.
CREATE TABLE device_commands (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    command_uuid CHAR(36) NOT NULL UNIQUE,
    device_id INT NOT NULL,
    requested_by INT NOT NULL,
    command_type ENUM('RESTART_SERVICE','REBOOT_DEVICE') NOT NULL,
    target_service ENUM('SENSORS','CAMERA','AI','COMMUNICATION') NULL,
    status ENUM('PENDING','EXECUTING','COMPLETED','FAILED','EXPIRED','UNKNOWN') NOT NULL DEFAULT 'PENDING',
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    expires_at DATETIME NOT NULL,
    started_at DATETIME NULL,
    finished_at DATETIME NULL,
    boot_id_before CHAR(36) NULL,
    result_message VARCHAR(500) NULL,
    FOREIGN KEY (device_id) REFERENCES devices(id),
    FOREIGN KEY (requested_by) REFERENCES users(id),
    INDEX idx_commands_queue (device_id, status, created_at),
    CHECK (expires_at > created_at),
    CHECK ((command_type = 'RESTART_SERVICE' AND target_service IS NOT NULL) OR (command_type = 'REBOOT_DEVICE' AND target_service IS NULL))
) ENGINE=InnoDB;

-- 10: One notification per recipient/event, with typed optional deep links.
CREATE TABLE notifications (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    user_id INT NOT NULL,
    event_key VARCHAR(191) NOT NULL,
    notification_type ENUM('DISEASE','TREATMENT','FOLLOW_UP','RECOVERY','IRRIGATION','ENVIRONMENTAL','NUTRIENT','TECHNICAL','CONNECTION') NOT NULL,
    title VARCHAR(150) NOT NULL,
    message TEXT NOT NULL,
    case_id BIGINT NULL,
    irrigation_session_id BIGINT NULL,
    dss_result_id BIGINT NULL,
    analysis_id BIGINT NULL,
    device_error_id BIGINT NULL,
    device_id INT NULL,
    is_read BOOLEAN NOT NULL DEFAULT FALSE,
    read_at DATETIME NULL,
    created_at DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
    FOREIGN KEY (user_id) REFERENCES users(id),
    FOREIGN KEY (case_id) REFERENCES disease_cases(id),
    FOREIGN KEY (irrigation_session_id) REFERENCES irrigation_sessions(id),
    FOREIGN KEY (dss_result_id) REFERENCES dss_results(id),
    FOREIGN KEY (analysis_id) REFERENCES ai_analyses(id),
    FOREIGN KEY (device_error_id) REFERENCES device_errors(id),
    FOREIGN KEY (device_id) REFERENCES devices(id),
    UNIQUE KEY uq_recipient_event (user_id, event_key),
    INDEX idx_notification_list (user_id, created_at),
    INDEX idx_notification_unread (user_id, is_read, created_at)
) ENGINE=InnoDB;

-- Application-level invariants (implement and test in Flask):
-- * Seed exactly one FARMER, one ADMIN and one registered device; no signup.
-- * Validate JWT token_version on access and refresh. Logout/reset invalidates
--   all sessions for that account; force password change when required.
-- * Accept fresh samples only for current DSS; do not backfill gaps.
-- * Atomic manual job claim; timeout abandoned jobs as FAILED, no blind AI retry.
-- * Case linking and follow-up completion require farmer verification of same plant;
--   only distinct accepted healthy images count; state transitions are transactional.
-- * NPK advice is disabled until validated; VALID input is not calibrated accuracy.
-- * Persist notification and state change in one transaction; push is best effort.
-- * Check admin role for commands; durable local command IDs (not an offline data queue).
--   Never blindly replay a command with ambiguous execution status.
-- * Preserve confirmed histories, enforce consistent case/analysis/treatment references,
--   and remove only eligible temporary images. No public access to image paths.
-- * MySQL timestamps are UTC by connection convention; no general audit log.

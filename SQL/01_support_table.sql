USE CollegNova;
-- Phase 4 supporting table: audit trail written by Trigger 2
CREATE TABLE Registration_Audit (
  audit_id        INT AUTO_INCREMENT PRIMARY KEY,
  registration_id VARCHAR(20) NOT NULL,
  old_status      ENUM('Pending','Confirmed','Cancelled') NOT NULL,
  new_status      ENUM('Pending','Confirmed','Cancelled') NOT NULL,
  changed_at      DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  changed_by      VARCHAR(100) NOT NULL
);

USE CollegNova;
DELIMITER $$

-- Trigger 1: validate every check-in before the Attendance row is stored
CREATE TRIGGER trg_attendance_before_insert
BEFORE INSERT ON Attendance
FOR EACH ROW
BEGIN
  DECLARE v_reg_status   VARCHAR(20) DEFAULT NULL;
  DECLARE v_event_status VARCHAR(20) DEFAULT NULL;
  DECLARE v_event_end    DATETIME    DEFAULT NULL;
  DECLARE v_active       INT         DEFAULT 0;

  SELECT r.registration_status, e.event_status, e.end_datetime
    INTO v_reg_status, v_event_status, v_event_end
  FROM Registration r
  JOIN Event e ON e.event_id = r.event_id
  WHERE r.registration_id = NEW.registration_id;

  IF v_reg_status IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Check-in rejected: registration does not exist';
  END IF;
  IF v_reg_status <> 'Confirmed' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Check-in rejected: registration is not Confirmed';
  END IF;
  IF v_event_status = 'Cancelled' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Check-in rejected: event is Cancelled';
  END IF;

  SELECT COUNT(*) INTO v_active
  FROM E_Ticket
  WHERE registration_id = NEW.registration_id AND ticket_status = 'Active';
  IF v_active = 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Check-in rejected: no Active e-ticket';
  END IF;

  IF NEW.check_in_datetime > v_event_end THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Check-in rejected: event has already ended';
  END IF;
END$$

-- Trigger 2: audit every status change and cancel tickets of a cancelled registration
CREATE TRIGGER trg_registration_after_update
AFTER UPDATE ON Registration
FOR EACH ROW
BEGIN
  IF OLD.registration_status = 'Cancelled' AND NEW.registration_status <> 'Cancelled' THEN
    SIGNAL SQLSTATE '45000'
      SET MESSAGE_TEXT = 'A cancelled registration cannot be reactivated; create a new one';
  END IF;

  IF OLD.registration_status <> NEW.registration_status THEN
    INSERT INTO Registration_Audit (registration_id, old_status, new_status, changed_by)
    VALUES (NEW.registration_id, OLD.registration_status, NEW.registration_status, USER());

    IF NEW.registration_status = 'Cancelled' THEN
      UPDATE E_Ticket
      SET ticket_status = 'Cancelled'
      WHERE registration_id = NEW.registration_id AND ticket_status = 'Active';
    END IF;
  END IF;
END$$

DELIMITER ;

USE CollegNova;
DELIMITER $$

-- Procedure 1: register a student for an event (optionally confirm and issue the e-ticket)
CREATE PROCEDURE sp_register_for_event(
  IN  p_student_id      VARCHAR(20),
  IN  p_event_id        VARCHAR(20),
  IN  p_auto_confirm    TINYINT,
  IN  p_reg_datetime    DATETIME,
  OUT p_registration_id VARCHAR(20),
  OUT p_ticket_id       VARCHAR(20),
  OUT p_message         VARCHAR(255))
BEGIN
  DECLARE v_student_status VARCHAR(20) DEFAULT NULL;
  DECLARE v_event_count    INT DEFAULT 0;
  DECLARE v_next           INT DEFAULT 0;
  DECLARE v_reg_status     VARCHAR(20);
  DECLARE v_when           DATETIME;
  DECLARE v_msg            VARCHAR(255);
  DECLARE duplicate_entry  CONDITION FOR 1062;

  DECLARE EXIT HANDLER FOR duplicate_entry
  BEGIN
    ROLLBACK;
    SET p_registration_id = NULL;
    SET p_ticket_id = NULL;
    SET p_message = 'Failed: student already has an active registration for this event';
  END;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    GET DIAGNOSTICS CONDITION 1 v_msg = MESSAGE_TEXT;
    ROLLBACK;
    SET p_registration_id = NULL;
    SET p_ticket_id = NULL;
    SET p_message = CONCAT('Failed: ', v_msg);
  END;

  SET p_registration_id = NULL;
  SET p_ticket_id = NULL;
  SET v_when = COALESCE(p_reg_datetime, NOW());
  SET v_reg_status = IF(p_auto_confirm = 1, 'Confirmed', 'Pending');

  SELECT student_status INTO v_student_status FROM Student WHERE student_id = p_student_id;
  IF v_student_status IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Student not found';
  END IF;
  IF v_student_status <> 'Active' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Student is not Active';
  END IF;
  SELECT COUNT(*) INTO v_event_count FROM Event WHERE event_id = p_event_id;
  IF v_event_count = 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Event not found';
  END IF;

  START TRANSACTION;
  SELECT COALESCE(MAX(CAST(SUBSTRING(registration_id, 2) AS UNSIGNED)), 0) + 1
    INTO v_next FROM Registration FOR UPDATE;
  SET p_registration_id = CONCAT('R', LPAD(v_next, 3, '0'));

  INSERT INTO Registration
    (registration_id, registration_datetime, registration_status, student_id, event_id)
  VALUES (p_registration_id, v_when, v_reg_status, p_student_id, p_event_id);

  IF v_reg_status = 'Confirmed' THEN
    SELECT COALESCE(MAX(CAST(SUBSTRING(ticket_id, 2) AS UNSIGNED)), 0) + 1
      INTO v_next FROM E_Ticket FOR UPDATE;
    SET p_ticket_id = CONCAT('T', LPAD(v_next, 3, '0'));
    INSERT INTO E_Ticket
      (ticket_id, issue_datetime, qr_code_reference, ticket_status, registration_id)
    VALUES (p_ticket_id, v_when,
            CONCAT('QR-', p_event_id, '-', p_registration_id), 'Active', p_registration_id);
  END IF;
  COMMIT;

  SET p_message = CONCAT('Success: registration ', p_registration_id, ' is ', v_reg_status,
                         IF(p_ticket_id IS NULL, '', CONCAT(', ticket ', p_ticket_id, ' issued')));
END$$

-- Procedure 2: check a student in by scanning the e-ticket QR reference
CREATE PROCEDURE sp_check_in(
  IN  p_qr_code       VARCHAR(255),
  IN  p_check_in      DATETIME,
  OUT p_attendance_id VARCHAR(20),
  OUT p_message       VARCHAR(255))
BEGIN
  DECLARE v_ticket_id VARCHAR(20) DEFAULT NULL;
  DECLARE v_reg_id    VARCHAR(20) DEFAULT NULL;
  DECLARE v_t_status  VARCHAR(20) DEFAULT NULL;
  DECLARE v_next      INT DEFAULT 0;
  DECLARE v_msg       VARCHAR(255);
  DECLARE duplicate_entry CONDITION FOR 1062;

  DECLARE EXIT HANDLER FOR duplicate_entry
  BEGIN
    ROLLBACK;
    SET p_attendance_id = NULL;
    SET p_message = 'Failed: this registration is already checked in';
  END;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    GET DIAGNOSTICS CONDITION 1 v_msg = MESSAGE_TEXT;
    ROLLBACK;
    SET p_attendance_id = NULL;
    SET p_message = CONCAT('Failed: ', v_msg);
  END;

  SET p_attendance_id = NULL;
  START TRANSACTION;

  SELECT ticket_id, registration_id, ticket_status
    INTO v_ticket_id, v_reg_id, v_t_status
  FROM E_Ticket WHERE qr_code_reference = p_qr_code FOR UPDATE;

  IF v_ticket_id IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Invalid QR code: no ticket found';
  END IF;
  IF v_t_status <> 'Active' THEN
    SET v_msg = CONCAT('Ticket ', v_ticket_id, ' is not Active (status: ', v_t_status, ')');
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = v_msg;
  END IF;

  SELECT COALESCE(MAX(CAST(SUBSTRING(attendance_id, 2) AS UNSIGNED)), 0) + 1
    INTO v_next FROM Attendance FOR UPDATE;
  SET p_attendance_id = CONCAT('A', LPAD(v_next, 3, '0'));

  INSERT INTO Attendance (attendance_id, check_in_datetime, registration_id)
  VALUES (p_attendance_id, COALESCE(p_check_in, NOW()), v_reg_id);   -- Trigger 1 validates

  UPDATE E_Ticket SET ticket_status = 'Used' WHERE ticket_id = v_ticket_id;
  COMMIT;

  SET p_message = CONCAT('Success: attendance ', p_attendance_id, ' recorded, ticket ',
                         v_ticket_id, ' marked Used');
END$$

DELIMITER ;

USE CollegNova;
DELIMITER $$

-- Function 1: seats still free for an event (function form of the derived attribute)
CREATE FUNCTION fn_available_seats(p_event_id VARCHAR(20))
RETURNS INT
READS SQL DATA
BEGIN
  DECLARE v_capacity  INT DEFAULT NULL;
  DECLARE v_confirmed INT DEFAULT 0;
  DECLARE v_found     TINYINT DEFAULT 1;
  DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_found = 0;

  SELECT capacity INTO v_capacity FROM Event WHERE event_id = p_event_id;
  IF v_found = 0 OR v_capacity IS NULL THEN
    RETURN -1;                          -- unknown event
  END IF;

  SELECT COUNT(*) INTO v_confirmed
  FROM Registration
  WHERE event_id = p_event_id AND registration_status = 'Confirmed';

  RETURN v_capacity - v_confirmed;
END$$

-- Function 2: percentage of a student's completed-event registrations actually attended
CREATE FUNCTION fn_attendance_rate(p_student_id VARCHAR(20))
RETURNS DECIMAL(5,2)
READS SQL DATA
BEGIN
  DECLARE v_exists   INT DEFAULT 0;
  DECLARE v_eligible INT DEFAULT 0;
  DECLARE v_attended INT DEFAULT 0;

  SELECT COUNT(*) INTO v_exists FROM Student WHERE student_id = p_student_id;
  IF v_exists = 0 THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Student not found';
  END IF;

  SELECT COUNT(*), COUNT(a.attendance_id) INTO v_eligible, v_attended
  FROM Registration r
  JOIN Event e ON e.event_id = r.event_id
  LEFT JOIN Attendance a ON a.registration_id = r.registration_id
  WHERE r.student_id = p_student_id
    AND r.registration_status = 'Confirmed'
    AND e.event_status = 'Completed';

  IF v_eligible = 0 THEN
    RETURN 0.00;                        -- nothing to attend yet: avoid division by zero
  END IF;
  RETURN ROUND(v_attended * 100 / v_eligible, 2);
END$$

DELIMITER ;

USE CollegNova;
DELIMITER $$

-- Cursor Program 1: row-by-row occupancy report for every event
CREATE PROCEDURE sp_event_occupancy_report()
BEGIN
  DECLARE v_done   TINYINT DEFAULT 0;
  DECLARE v_id     VARCHAR(20);
  DECLARE v_title  VARCHAR(150);
  DECLARE v_cap    INT;
  DECLARE v_status VARCHAR(20);
  DECLARE v_avail  INT;
  DECLARE v_pct    DECIMAL(5,2);
  DECLARE v_flag   VARCHAR(20);
  DECLARE v_msg    VARCHAR(255);

  DECLARE cur_events CURSOR FOR
    SELECT event_id, title, capacity, event_status FROM Event ORDER BY start_datetime;
  DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = 1;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    GET DIAGNOSTICS CONDITION 1 v_msg = MESSAGE_TEXT;
    DROP TEMPORARY TABLE IF EXISTS tmp_occupancy;
    SELECT CONCAT('Report failed: ', v_msg) AS error_message;
  END;

  DROP TEMPORARY TABLE IF EXISTS tmp_occupancy;
  CREATE TEMPORARY TABLE tmp_occupancy (
    event_id VARCHAR(20), title VARCHAR(150), status VARCHAR(20),
    capacity INT, confirmed INT, available INT,
    occ_pct DECIMAL(5,2), flag VARCHAR(20));

  OPEN cur_events;
  read_loop: LOOP
    FETCH cur_events INTO v_id, v_title, v_cap, v_status;
    IF v_done = 1 THEN
      LEAVE read_loop;
    END IF;
    SET v_avail = fn_available_seats(v_id);
    SET v_pct   = ROUND((v_cap - v_avail) * 100 / v_cap, 2);
    SET v_flag  = CASE WHEN v_status = 'Cancelled' THEN 'CANCELLED'
                       WHEN v_avail <= 0          THEN 'FULL'
                       WHEN v_pct >= 75           THEN 'FILLING FAST'
                       WHEN v_pct < 10            THEN 'LOW TURNOUT'
                       ELSE 'NORMAL' END;
    INSERT INTO tmp_occupancy
    VALUES (v_id, v_title, v_status, v_cap, v_cap - v_avail, v_avail, v_pct, v_flag);
  END LOOP;
  CLOSE cur_events;

  SELECT * FROM tmp_occupancy ORDER BY occ_pct DESC, event_id;
  DROP TEMPORARY TABLE tmp_occupancy;
END$$

-- Cursor Program 2: cancel Pending registrations of events that have already started
CREATE PROCEDURE sp_expire_pending_registrations(
  IN  p_as_of           DATETIME,
  OUT p_cancelled_count INT)
BEGIN
  DECLARE v_done   TINYINT DEFAULT 0;
  DECLARE v_reg_id VARCHAR(20);
  DECLARE v_msg    VARCHAR(255);

  DECLARE cur_pending CURSOR FOR
    SELECT r.registration_id
    FROM Registration r
    JOIN Event e ON e.event_id = r.event_id
    WHERE r.registration_status = 'Pending' AND e.start_datetime <= p_as_of
    ORDER BY r.registration_id;
  DECLARE CONTINUE HANDLER FOR NOT FOUND SET v_done = 1;
  DECLARE EXIT HANDLER FOR SQLEXCEPTION
  BEGIN
    GET DIAGNOSTICS CONDITION 1 v_msg = MESSAGE_TEXT;
    ROLLBACK;
    SET p_cancelled_count = -1;
    SELECT CONCAT('Processing failed and rolled back: ', v_msg) AS error_message;
  END;

  SET p_cancelled_count = 0;
  IF p_as_of IS NULL THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'p_as_of must not be NULL';
  END IF;

  START TRANSACTION;
  OPEN cur_pending;
  fetch_loop: LOOP
    FETCH cur_pending INTO v_reg_id;
    IF v_done = 1 THEN
      LEAVE fetch_loop;
    END IF;
    UPDATE Registration SET registration_status = 'Cancelled' WHERE registration_id = v_reg_id;
    SET p_cancelled_count = p_cancelled_count + 1;
  END LOOP;
  CLOSE cur_pending;
  COMMIT;
END$$

DELIMITER ;

USE CollegNova;
-- Demonstration script used for every figure in the Phase 4 report.
-- Run after 00 to 05, in this order, on a fresh database.

-- Server version and tables
SELECT VERSION();
SHOW TABLES;

-- Structure of Registration_Audit
SELECT column_name, column_type, is_nullable, column_default
FROM information_schema.columns
WHERE table_schema = 'CollegNova' AND table_name = 'Registration_Audit'
ORDER BY ordinal_position;

-- Function 1: fn_available_seats called inside SELECT, with an unknown event and a cross-check against the Phase 3 view
SELECT event_id, title, capacity, fn_available_seats(event_id) AS available_seats
FROM Event;
SELECT fn_available_seats('E99') AS unknown_event;
SELECT e.event_id, fn_available_seats(e.event_id) AS by_function,
       v.available_seats AS by_view
FROM Event e JOIN EventAvailability v ON v.event_id = e.event_id
ORDER BY e.event_id;

-- Function 2: fn_attendance_rate for all students, then the two error cases
SELECT student_id, first_name, fn_attendance_rate(student_id) AS attendance_rate
FROM Student;
SELECT fn_attendance_rate('S999');
SELECT fn_attendance_rate(NULL);

-- Cursor Program 1: CALL sp_event_occupancy_report()
CALL sp_event_occupancy_report();

-- Cursor Program 1 with temporary test events (rolled back afterwards) to show the FULL and FILLING FAST flags
START TRANSACTION;
INSERT INTO Event (event_id, title, start_datetime, end_datetime, capacity, category,
                   venue_id, organizer_id)
VALUES ('E97','Mini Hack','2027-01-10 10:00:00','2027-01-10 12:00:00',4,'Workshop','V03','O01'),
       ('E98','Quiz Final','2027-01-11 10:00:00','2027-01-11 12:00:00',2,'Cultural','V03','O01');
INSERT INTO Registration (registration_id, registration_datetime, registration_status,
                          student_id, event_id)
VALUES ('R971','2026-12-01 10:00:00','Confirmed','S001','E97'),
       ('R972','2026-12-01 10:05:00','Confirmed','S002','E97'),
       ('R973','2026-12-01 10:10:00','Confirmed','S003','E97'),
       ('R981','2026-12-01 10:15:00','Confirmed','S001','E98'),
       ('R982','2026-12-01 10:20:00','Confirmed','S002','E98');
CALL sp_event_occupancy_report();
ROLLBACK;
SELECT COUNT(*) AS test_events_left FROM Event WHERE event_id IN ('E97','E98');

-- Procedure 1: successful registration with automatic confirmation and ticket
CALL sp_register_for_event('S004','E01',1,'2026-11-10 10:00:00',@rid,@tid,@msg);
SELECT @rid AS registration_id, @tid AS ticket_id, @msg AS message;
SELECT * FROM Registration WHERE registration_id = @rid;
SELECT ticket_id, qr_code_reference, ticket_status, registration_id
FROM E_Ticket WHERE registration_id = @rid;

-- Procedure 1: pending registration and handled failures (duplicate, unknown student)
CALL sp_register_for_event('S005','E02',0,'2026-11-18 09:00:00',@rid,@tid,@msg);
SELECT @rid AS registration_id, @tid AS ticket_id, @msg AS message;
CALL sp_register_for_event('S004','E01',1,'2026-11-11 10:00:00',@rid,@tid,@msg);
SELECT @rid AS registration_id, @tid AS ticket_id, @msg AS message;
CALL sp_register_for_event('S900','E01',1,'2026-11-11 10:00:00',@rid,@tid,@msg);
SELECT @rid AS registration_id, @tid AS ticket_id, @msg AS message;

-- Procedure 1: business-rule failures raised by Phase 3 triggers are caught and rolled back
CALL sp_register_for_event('S001','E05',1,'2026-11-10 10:00:00',@rid,@tid,@msg);
SELECT @rid AS registration_id, @tid AS ticket_id, @msg AS message;
CALL sp_register_for_event('S003','E04',1,'2026-10-16 10:00:00',@rid,@tid,@msg);
SELECT @rid AS registration_id, @tid AS ticket_id, @msg AS message;
SELECT COUNT(*) AS registrations_total FROM Registration;

-- Procedure 2: successful check-in by QR code
CALL sp_check_in('QR-E01-R009','2026-11-20 09:20:00',@aid,@msg);
SELECT @aid AS attendance_id, @msg AS message;
SELECT * FROM Attendance;
SELECT ticket_id, ticket_status, registration_id FROM E_Ticket
WHERE registration_id = 'R009';

-- Procedure 2: handled failures (reused ticket, fake QR, late check-in)
CALL sp_check_in('QR-E01-R009','2026-11-20 09:30:00',@aid,@msg);
SELECT @aid AS attendance_id, @msg AS message;
CALL sp_check_in('QR-FAKE-0000','2026-11-20 09:30:00',@aid,@msg);
SELECT @aid AS attendance_id, @msg AS message;

-- Procedure 2 late
CALL sp_check_in('QR-HACK26-0001B','2026-11-21 10:00:00',@aid,@msg);
SELECT @aid AS attendance_id, @msg AS message;
SELECT ticket_id, ticket_status FROM E_Ticket WHERE ticket_id = 'T005';

-- Trigger 1: direct INSERTs into Attendance rejected by trg_attendance_before_insert
INSERT INTO Attendance (attendance_id, check_in_datetime, registration_id)
VALUES ('A090','2026-11-22 10:05:00','R003');
INSERT INTO Attendance (attendance_id, check_in_datetime, registration_id)
VALUES ('A091','2026-12-05 17:30:00','R008');
INSERT INTO Attendance (attendance_id, check_in_datetime, registration_id)
VALUES ('A092','2026-11-21 10:00:00','R001');
INSERT INTO Attendance (attendance_id, check_in_datetime, registration_id)
VALUES ('A093','2026-11-20 10:00:00','R777');
SELECT COUNT(*) AS attendance_rows FROM Attendance;

-- Trigger 2: cancelling a registration fires the audit insert and the ticket cancellation
UPDATE Registration SET registration_status = 'Cancelled'
WHERE registration_id = 'R002';
SELECT * FROM Registration_Audit;
SELECT ticket_id, ticket_status, active_ticket_key FROM E_Ticket
WHERE registration_id = 'R002';

-- Trigger 2: reactivating a cancelled registration is blocked with SIGNAL
UPDATE Registration SET registration_status = 'Confirmed'
WHERE registration_id = 'R002';
SELECT registration_id, registration_status FROM Registration
WHERE registration_id = 'R002';
SELECT COUNT(*) AS audit_rows FROM Registration_Audit;

-- Cursor Program 2: cancelling Pending registrations of events that have started
SELECT registration_id, student_id, event_id, registration_status
FROM Registration WHERE registration_status = 'Pending';
CALL sp_expire_pending_registrations('2026-11-23 00:00:00', @n);
SELECT @n AS cancelled_count;

-- Cursor 2 result
SELECT registration_id, registration_status FROM Registration
WHERE registration_id IN ('R003','R010');
SELECT * FROM Registration_Audit;

-- Cursor Program 2: nothing left to process, and a NULL argument handled
CALL sp_expire_pending_registrations('2026-11-23 00:00:00', @n);
SELECT @n AS cancelled_count;
CALL sp_expire_pending_registrations(NULL, @n);
SELECT @n AS cancelled_count;

-- The eight Phase 4 programs as stored in the database
SELECT routine_name AS program_name, routine_type AS type
FROM information_schema.routines
WHERE routine_schema = 'CollegNova'
  AND routine_name NOT IN ('sp_check_event','sp_seat_check')
ORDER BY routine_type DESC, routine_name;
SELECT trigger_name, event_object_table AS on_table, action_timing AS timing,
       event_manipulation AS event
FROM information_schema.triggers
WHERE trigger_schema = 'CollegNova'
  AND trigger_name IN ('trg_attendance_before_insert','trg_registration_after_update');


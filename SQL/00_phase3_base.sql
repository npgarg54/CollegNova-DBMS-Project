-- CollegNova Phase 3 base schema and sample data (reproduced from the Phase 3 report)
DROP DATABASE IF EXISTS CollegNova;
CREATE DATABASE CollegNova;
USE CollegNova;

CREATE TABLE Department (
  department_id VARCHAR(20) PRIMARY KEY,
  department_name VARCHAR(100) NOT NULL,
  office_email VARCHAR(254) NOT NULL UNIQUE
);
CREATE TABLE Program (
  program_id VARCHAR(20) PRIMARY KEY,
  program_name VARCHAR(100) NOT NULL UNIQUE,
  department_id VARCHAR(20) NOT NULL,
  duration_years TINYINT UNSIGNED NOT NULL,
  CONSTRAINT fk_program_department FOREIGN KEY (department_id) REFERENCES Department(department_id),
  CONSTRAINT chk_program_duration CHECK (duration_years BETWEEN 1 AND 6)
);
CREATE TABLE Student (
  student_id VARCHAR(20) PRIMARY KEY,
  first_name VARCHAR(60) NOT NULL,
  last_name VARCHAR(60) NOT NULL,
  email VARCHAR(254) NOT NULL UNIQUE,
  phone VARCHAR(20) NULL,
  year_of_study TINYINT UNSIGNED NOT NULL,
  student_status ENUM('Active','Inactive') NOT NULL DEFAULT 'Active',
  program_id VARCHAR(20) NOT NULL,
  CONSTRAINT fk_student_program FOREIGN KEY (program_id) REFERENCES Program(program_id),
  CONSTRAINT chk_student_year CHECK (year_of_study >= 1)
);
CREATE TABLE Club (
  club_id VARCHAR(20) PRIMARY KEY,
  club_name VARCHAR(120) NOT NULL UNIQUE,
  description TEXT NULL,
  formation_date DATE NOT NULL,
  club_status ENUM('Active','Inactive') NOT NULL DEFAULT 'Active'
);
CREATE TABLE ClubMembership (
  membership_id VARCHAR(20) PRIMARY KEY,
  student_id VARCHAR(20) NOT NULL,
  club_id VARCHAR(20) NOT NULL,
  joined_on DATE NOT NULL DEFAULT (CURRENT_DATE),
  left_on DATE NULL,
  CONSTRAINT fk_membership_student FOREIGN KEY (student_id) REFERENCES Student(student_id),
  CONSTRAINT fk_membership_club FOREIGN KEY (club_id) REFERENCES Club(club_id),
  CONSTRAINT chk_membership_dates CHECK (left_on IS NULL OR left_on >= joined_on)
);
CREATE TABLE Venue (
  venue_id VARCHAR(20) PRIMARY KEY,
  venue_name VARCHAR(120) NOT NULL,
  building VARCHAR(100) NOT NULL,
  room_number VARCHAR(30) NULL,
  venue_capacity INT UNSIGNED NOT NULL,
  CONSTRAINT chk_venue_capacity CHECK (venue_capacity > 0)
);
CREATE TABLE Organizer (
  organizer_id VARCHAR(20) PRIMARY KEY,
  organizer_name VARCHAR(120) NOT NULL,
  role VARCHAR(60) NOT NULL,
  email VARCHAR(254) NOT NULL UNIQUE,
  phone VARCHAR(20) NOT NULL,
  organizer_status ENUM('Active','Inactive') NOT NULL DEFAULT 'Active'
);
CREATE TABLE Event (
  event_id VARCHAR(20) PRIMARY KEY,
  title VARCHAR(150) NOT NULL,
  description TEXT NULL,
  start_datetime DATETIME NOT NULL,
  end_datetime DATETIME NOT NULL,
  capacity INT UNSIGNED NOT NULL,
  event_status ENUM('Upcoming','Ongoing','Completed','Cancelled') NOT NULL DEFAULT 'Upcoming',
  category VARCHAR(60) NOT NULL,
  club_id VARCHAR(20) NULL,
  venue_id VARCHAR(20) NOT NULL,
  organizer_id VARCHAR(20) NOT NULL,
  CONSTRAINT fk_event_club FOREIGN KEY (club_id) REFERENCES Club(club_id),
  CONSTRAINT fk_event_venue FOREIGN KEY (venue_id) REFERENCES Venue(venue_id),
  CONSTRAINT fk_event_organizer FOREIGN KEY (organizer_id) REFERENCES Organizer(organizer_id),
  CONSTRAINT chk_event_dates CHECK (end_datetime > start_datetime),
  CONSTRAINT chk_event_capacity CHECK (capacity > 0)
);
CREATE TABLE Registration (
  registration_id VARCHAR(20) PRIMARY KEY,
  registration_datetime DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  registration_status ENUM('Pending','Confirmed','Cancelled') NOT NULL DEFAULT 'Pending',
  student_id VARCHAR(20) NOT NULL,
  event_id VARCHAR(20) NOT NULL,
  active_flag TINYINT GENERATED ALWAYS AS
    (CASE WHEN registration_status = 'Cancelled' THEN NULL ELSE 1 END) STORED,
  CONSTRAINT fk_registration_student FOREIGN KEY (student_id) REFERENCES Student(student_id),
  CONSTRAINT fk_registration_event FOREIGN KEY (event_id) REFERENCES Event(event_id),
  CONSTRAINT uq_active_registration UNIQUE (student_id, event_id, active_flag)
);
CREATE TABLE E_Ticket (
  ticket_id VARCHAR(20) PRIMARY KEY,
  issue_datetime DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  qr_code_reference VARCHAR(255) NOT NULL UNIQUE,
  ticket_status ENUM('Active','Used','Cancelled') NOT NULL DEFAULT 'Active',
  registration_id VARCHAR(20) NOT NULL,
  active_ticket_key VARCHAR(20) GENERATED ALWAYS AS
    (CASE WHEN ticket_status = 'Active' THEN registration_id ELSE NULL END) STORED,
  CONSTRAINT fk_ticket_registration FOREIGN KEY (registration_id) REFERENCES Registration(registration_id),
  CONSTRAINT uq_one_active_ticket UNIQUE (active_ticket_key)
);
CREATE TABLE Attendance (
  attendance_id VARCHAR(20) PRIMARY KEY,
  check_in_datetime DATETIME NOT NULL DEFAULT CURRENT_TIMESTAMP,
  registration_id VARCHAR(20) NOT NULL UNIQUE,
  CONSTRAINT fk_attendance_registration FOREIGN KEY (registration_id) REFERENCES Registration(registration_id)
);
CREATE VIEW EventAvailability AS
SELECT e.event_id, e.title, e.capacity,
  e.capacity - COUNT(r.registration_id) AS available_seats
FROM Event e
LEFT JOIN Registration r ON r.event_id = e.event_id AND r.registration_status = 'Confirmed'
GROUP BY e.event_id, e.title, e.capacity;

DELIMITER $$
CREATE TRIGGER trg_student_year_ins BEFORE INSERT ON Student
FOR EACH ROW
BEGIN
  IF NEW.year_of_study > (SELECT duration_years FROM Program WHERE program_id = NEW.program_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'year_of_study exceeds the duration of the program';
  END IF;
END$$
CREATE TRIGGER trg_student_year_upd BEFORE UPDATE ON Student
FOR EACH ROW
BEGIN
  IF NEW.year_of_study > (SELECT duration_years FROM Program WHERE program_id = NEW.program_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'year_of_study exceeds the duration of the program';
  END IF;
END$$
CREATE PROCEDURE sp_check_event(IN p_event VARCHAR(20), IN p_venue VARCHAR(20),
  IN p_cap INT UNSIGNED, IN p_start DATETIME, IN p_end DATETIME, IN p_status VARCHAR(20))
BEGIN
  IF p_cap > (SELECT venue_capacity FROM Venue WHERE venue_id = p_venue) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Event capacity exceeds venue capacity';
  END IF;
  IF p_status <> 'Cancelled' AND EXISTS (SELECT 1 FROM Event
     WHERE venue_id = p_venue AND event_id <> p_event AND event_status <> 'Cancelled'
       AND p_start < end_datetime AND p_end > start_datetime) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Venue already booked for an overlapping event';
  END IF;
END$$
CREATE TRIGGER trg_event_ins BEFORE INSERT ON Event
FOR EACH ROW
BEGIN
  CALL sp_check_event(NEW.event_id, NEW.venue_id, NEW.capacity,
    NEW.start_datetime, NEW.end_datetime, NEW.event_status);
END$$
CREATE TRIGGER trg_event_upd BEFORE UPDATE ON Event
FOR EACH ROW
BEGIN
  CALL sp_check_event(NEW.event_id, NEW.venue_id, NEW.capacity,
    NEW.start_datetime, NEW.end_datetime, NEW.event_status);
END$$
CREATE PROCEDURE sp_seat_check(IN p_reg VARCHAR(20), IN p_event VARCHAR(20), IN p_status VARCHAR(20))
BEGIN
  IF p_status = 'Confirmed' AND
     (SELECT COUNT(*) FROM Registration
      WHERE event_id = p_event AND registration_status = 'Confirmed' AND registration_id <> p_reg)
     >= (SELECT capacity FROM Event WHERE event_id = p_event) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Event is full: confirmed registrations would exceed capacity';
  END IF;
END$$
CREATE TRIGGER trg_registration_ins BEFORE INSERT ON Registration
FOR EACH ROW
BEGIN
  IF (SELECT event_status FROM Event WHERE event_id = NEW.event_id) = 'Cancelled' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'A cancelled event cannot accept registrations';
  END IF;
  IF NEW.registration_datetime >= (SELECT start_datetime FROM Event WHERE event_id = NEW.event_id) THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Registration must be made before the event starts';
  END IF;
  CALL sp_seat_check(NEW.registration_id, NEW.event_id, NEW.registration_status);
END$$
CREATE TRIGGER trg_registration_upd BEFORE UPDATE ON Registration
FOR EACH ROW
BEGIN
  CALL sp_seat_check(NEW.registration_id, NEW.event_id, NEW.registration_status);
END$$
CREATE TRIGGER trg_ticket_ins BEFORE INSERT ON E_Ticket
FOR EACH ROW
BEGIN
  IF (SELECT registration_status FROM Registration
      WHERE registration_id = NEW.registration_id) <> 'Confirmed' THEN
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 'Only a confirmed registration can have an e-ticket';
  END IF;
END$$
DELIMITER ;

INSERT INTO Department VALUES
  ('D01','Computer Science and Engineering','cse@collegnova.edu'),
  ('D02','Electronics and Communication','ece@collegnova.edu'),
  ('D03','Mechanical Engineering','me@collegnova.edu');
INSERT INTO Program (program_id, program_name, department_id, duration_years) VALUES
  ('P01','B.Tech CSE','D01',4),('P02','M.Tech CSE','D01',2),
  ('P03','B.Tech ECE','D02',4),('P04','B.Tech ME','D03',4);
INSERT INTO Student (student_id, first_name, last_name, email, phone, year_of_study, student_status, program_id) VALUES
  ('S001','Narayan','Prasad','narayan.prasad@collegnova.edu','9810000001',2,'Active','P01'),
  ('S002','Aarav','Sharma','aarav.sharma@collegnova.edu','9810000002',1,'Active','P01'),
  ('S003','Simran','Kaur','simran.kaur@collegnova.edu',NULL,3,'Active','P03'),
  ('S004','Rohan','Verma','rohan.verma@collegnova.edu','9810000004',2,'Active','P04'),
  ('S005','Isha','Mehta','isha.mehta@collegnova.edu','9810000005',1,'Active','P02');
INSERT INTO Club (club_id, club_name, description, formation_date, club_status) VALUES
  ('C01','Coding Club','Programming contests and hackathons','2019-08-01','Active'),
  ('C02','Robotics Club','Robots, drones and embedded systems','2018-09-15','Active'),
  ('C03','Cultural Society','Music, dance and drama','2015-07-20','Active'),
  ('C04','Photography Club',NULL,'2020-01-10','Inactive');
INSERT INTO ClubMembership (membership_id, student_id, club_id, joined_on, left_on) VALUES
  ('M001','S001','C01','2025-08-10',NULL),
  ('M002','S002','C01','2026-08-12',NULL),
  ('M003','S003','C02','2025-09-01','2026-03-15'),
  ('M004','S001','C02','2026-01-20',NULL),
  ('M005','S003','C02','2026-08-20',NULL);
INSERT INTO Venue VALUES
  ('V01','Main Auditorium','Block A','A-101',500),
  ('V02','Seminar Hall','Block B','B-205',150),
  ('V03','Open Air Theatre','Central Campus',NULL,800);
INSERT INTO Organizer VALUES
  ('O01','Dr. Meena Gupta','Faculty Coordinator','meena.gupta@collegnova.edu','9820000001','Active'),
  ('O02','Karan Malhotra','Club Representative','karan.malhotra@collegnova.edu','9820000002','Active'),
  ('O03','Priya Singh','Student Affairs Staff','priya.singh@collegnova.edu','9820000003','Active');
INSERT INTO Event (event_id, title, description, start_datetime, end_datetime, capacity, event_status, category, club_id, venue_id, organizer_id) VALUES
  ('E01','Hackathon 2026','24-hour coding competition','2026-11-20 09:00:00','2026-11-20 18:00:00',200,'Upcoming','Competition','C01','V01','O02'),
  ('E02','Robotics Workshop','Hands-on line-follower robot build','2026-11-22 10:00:00','2026-11-22 13:00:00',100,'Upcoming','Workshop','C02','V02','O01'),
  ('E03','Cultural Fest Night','Annual college cultural night','2026-12-05 17:00:00','2026-12-05 22:00:00',600,'Upcoming','Cultural',NULL,'V03','O03'),
  ('E04','Web Development Workshop','Intro to HTML, CSS and JS','2026-10-15 10:00:00','2026-10-15 13:00:00',100,'Completed','Workshop','C01','V02','O01'),
  ('E05','Quiz Night','Inter-department quiz','2026-11-25 18:00:00','2026-11-25 20:00:00',50,'Cancelled','Cultural','C03','V02','O03');
INSERT INTO Registration (registration_id, registration_datetime, registration_status, student_id, event_id) VALUES
  ('R001','2026-11-01 10:00:00','Confirmed','S001','E01'),
  ('R002','2026-11-01 11:30:00','Confirmed','S002','E01'),
  ('R003','2026-11-02 09:15:00','Pending','S003','E02'),
  ('R004','2026-10-10 14:00:00','Confirmed','S001','E04'),
  ('R005','2026-10-11 16:20:00','Confirmed','S004','E04'),
  ('R006','2026-11-02 12:00:00','Cancelled','S002','E02'),
  ('R007','2026-11-03 18:45:00','Confirmed','S002','E02'),
  ('R008','2026-11-04 15:10:00','Confirmed','S005','E03');
INSERT INTO E_Ticket (ticket_id, issue_datetime, qr_code_reference, ticket_status, registration_id) VALUES
  ('T001','2026-11-01 10:05:00','QR-HACK26-0001','Cancelled','R001'),
  ('T002','2026-11-01 11:35:00','QR-HACK26-0002','Active','R002'),
  ('T003','2026-10-10 14:05:00','QR-WEB26-0001','Used','R004'),
  ('T004','2026-10-11 16:25:00','QR-WEB26-0002','Used','R005'),
  ('T005','2026-11-05 09:00:00','QR-HACK26-0001B','Active','R001');
INSERT INTO Attendance (attendance_id, check_in_datetime, registration_id) VALUES
  ('A001','2026-10-15 09:48:00','R004'),
  ('A002','2026-10-15 09:55:00','R005');

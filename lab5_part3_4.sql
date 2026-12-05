USE lab5_analyses;


CREATE TABLE IF NOT EXISTS analysis_statistics (
    id INT AUTO_INCREMENT PRIMARY KEY,
    report_date DATE NOT NULL,
    avg_planned DECIMAL(20,2),
    sum_planned BIGINT,
    max_planned BIGINT,
    min_planned BIGINT
);


DELIMITER //

CREATE PROCEDURE calculate_statistics()
BEGIN
    INSERT INTO analysis_statistics
    (report_date, avg_planned, sum_planned, max_planned, min_planned)
    SELECT CURDATE(),
           AVG(total_planned),
           SUM(total_planned),
           MAX(total_planned),
           MIN(total_planned)
    FROM analysis_rows
    WHERE row_type = 'analysis';
END //

DELIMITER ;


CALL calculate_statistics();

SELECT * FROM analysis_statistics;

DELIMITER //

CREATE PROCEDURE get_emergency(IN min_count INT)
BEGIN
    SELECT analysis_name, total_emergency
    FROM analysis_rows
    WHERE row_type = 'analysis'
      AND total_emergency > min_count
    ORDER BY total_emergency DESC;
END //

DELIMITER ;

CALL get_emergency(1000);


DELIMITER //

CREATE FUNCTION count_planned(min_count INT)
RETURNS INT
READS SQL DATA
BEGIN
    DECLARE result INT;

    SELECT COUNT(*) INTO result
    FROM analysis_rows
    WHERE row_type = 'analysis'
      AND total_planned > min_count;

    RETURN result;
END //

CREATE FUNCTION count_emergency(min_count INT)
RETURNS INT
READS SQL DATA
BEGIN
    DECLARE result INT;

    SELECT COUNT(*) INTO result
    FROM analysis_rows
    WHERE row_type = 'analysis'
      AND total_emergency > min_count;

    RETURN result;
END //

DELIMITER ;

SELECT count_planned(1000);
SELECT count_emergency(1000);


CREATE TABLE analysis_counter (
    id INT PRIMARY KEY,
    total_count INT NOT NULL
);

INSERT INTO analysis_counter
SELECT 1, COUNT(*)
FROM analysis_rows
WHERE row_type = 'analysis';

SELECT * FROM analysis_counter;


DELIMITER //

CREATE TRIGGER analysis_insert
AFTER INSERT ON analysis_rows
FOR EACH ROW
BEGIN
    IF NEW.row_type = 'analysis' THEN
        UPDATE analysis_counter
        SET total_count = total_count + 1
        WHERE id = 1;
    END IF;
END //

CREATE TRIGGER analysis_delete
AFTER DELETE ON analysis_rows
FOR EACH ROW
BEGIN
    IF OLD.row_type = 'analysis' THEN
        UPDATE analysis_counter
        SET total_count = total_count - 1
        WHERE id = 1;
    END IF;
END //

DELIMITER ;

SHOW TRIGGERS;


CREATE TABLE analysis_backup LIKE analysis_rows;

CREATE TABLE emergency_backup (
    row_num INT PRIMARY KEY,
    analysis_name VARCHAR(255),
    total_emergency BIGINT
);


DELIMITER //

CREATE PROCEDURE backup_analyses()
BEGIN
    DECLARE finished INT DEFAULT 0;
    DECLARE num INT;

    DECLARE cur CURSOR FOR
        SELECT row_num FROM analysis_rows;

    DECLARE CONTINUE HANDLER FOR NOT FOUND
        SET finished = 1;

    DELETE FROM analysis_backup;

    OPEN cur;

    read_loop: LOOP
        FETCH cur INTO num;

        IF finished = 1 THEN
            LEAVE read_loop;
        END IF;

        INSERT INTO analysis_backup
        SELECT * FROM analysis_rows
        WHERE row_num = num;
    END LOOP;

    CLOSE cur;
END //

CREATE PROCEDURE backup_emergency()
BEGIN
    DECLARE finished INT DEFAULT 0;
    DECLARE num INT;
    DECLARE a_name VARCHAR(255);
    DECLARE amount BIGINT;

    DECLARE cur CURSOR FOR
        SELECT row_num, analysis_name, total_emergency
        FROM analysis_rows
        WHERE row_type = 'analysis'
          AND total_emergency > 1000;

    DECLARE CONTINUE HANDLER FOR NOT FOUND
        SET finished = 1;

    DELETE FROM emergency_backup;

    OPEN cur;

    read_loop: LOOP
        FETCH cur INTO num, a_name, amount;

        IF finished = 1 THEN
            LEAVE read_loop;
        END IF;

        INSERT INTO emergency_backup
        VALUES (num, a_name, amount);
    END LOOP;

    CLOSE cur;
END //

DELIMITER ;


CALL backup_analyses();
CALL backup_emergency();

SELECT * FROM analysis_backup;
SELECT * FROM emergency_backup;

USE lab5_analyses;

DROP TABLE IF EXISTS analytics_clean;
DROP TABLE IF EXISTS analytics_data;

CREATE TABLE analytics_data (
    row_num INT,
    section_name VARCHAR(120),
    analysis_name VARCHAR(255),
    total_planned VARCHAR(50),
    total_emergency VARCHAR(50)
);

LOAD DATA INFILE 'C:/xampp/tmp/analyses.csv'
INTO TABLE analytics_data
CHARACTER SET utf8mb4
FIELDS TERMINATED BY ','
OPTIONALLY ENCLOSED BY '"'
ESCAPED BY '"'
LINES TERMINATED BY '\n'
IGNORE 1 LINES
(row_num, section_name, analysis_name,
 total_planned, @emergency)
SET total_emergency = TRIM(TRAILING '\r' FROM @emergency);

SELECT * FROM analytics_data;

UPDATE analytics_data
SET total_planned = NULL
ORDER BY row_num
LIMIT 1;

INSERT INTO analytics_data
SELECT *
FROM analytics_data
ORDER BY row_num
LIMIT 1;

UPDATE analytics_data
SET total_emergency = '999999999'
ORDER BY row_num DESC
LIMIT 1;

SELECT *
FROM analytics_data
WHERE ISNULL(total_planned)
   OR ISNULL(total_emergency);

SELECT analysis_name,
       COALESCE(total_planned, 0) AS planned,
       COALESCE(total_emergency, 0) AS emergency
FROM analytics_data;

SELECT row_num, analysis_name, COUNT(*) AS amount
FROM analytics_data
GROUP BY row_num, analysis_name
HAVING COUNT(*) > 1;

UPDATE analytics_data
SET section_name = UPPER(TRIM(section_name));

SELECT analysis_name,
       CONVERT(REPLACE(total_planned, ' ', ''), SIGNED) AS planned,
       CONVERT(REPLACE(total_emergency, ' ', ''), SIGNED) AS emergency
FROM analytics_data;

CREATE TABLE analytics_clean AS
SELECT DISTINCT
       row_num,
       section_name,
       analysis_name,
       CONVERT(NULLIF(REPLACE(total_planned, ' ', ''), ''), SIGNED)
           AS total_planned,
       CONVERT(NULLIF(REPLACE(total_emergency, ' ', ''), ''), SIGNED)
           AS total_emergency
FROM analytics_data;

SELECT *
FROM analytics_clean
WHERE total_emergency >
(
    SELECT AVG(total_emergency)
           + 3 * STDDEV_POP(total_emergency)
    FROM analytics_clean
);

UPDATE analytics_clean AS c
JOIN analysis_rows AS r
ON c.row_num = r.row_num
SET c.total_emergency = r.total_emergency
WHERE c.total_emergency = 999999999;

UPDATE analytics_clean AS c
JOIN analysis_rows AS r
ON c.row_num = r.row_num
SET c.total_planned = r.total_planned
WHERE c.total_planned IS NULL;

SELECT AVG(total_planned) AS average,
       SUM(total_planned) AS total,
       MIN(total_planned) AS minimum,
       MAX(total_planned) AS maximum,
       STDDEV_POP(total_planned) AS deviation
FROM analytics_clean;

SELECT total_planned, COUNT(*) AS frequency
FROM analytics_clean
WHERE total_planned IS NOT NULL
GROUP BY total_planned
ORDER BY frequency DESC
LIMIT 1;

SELECT DISTINCT
    PERCENTILE_CONT(0.25)
        WITHIN GROUP (ORDER BY total_planned)
        OVER () AS q1,
    MEDIAN(total_planned)
        OVER () AS median,
    PERCENTILE_CONT(0.75)
        WITHIN GROUP (ORDER BY total_planned)
        OVER () AS q3
FROM analytics_clean
WHERE total_planned IS NOT NULL;

SELECT analysis_name,
       total_planned,
       DENSE_RANK() OVER (
           ORDER BY total_planned DESC
       ) AS ranking
FROM analytics_clean
WHERE total_planned IS NOT NULL;

SELECT analysis_name,
       total_planned,
       NTILE(4) OVER (
           ORDER BY total_planned DESC, row_num
       ) AS group_number
FROM analytics_clean
WHERE total_planned IS NOT NULL;

SELECT analysis_name,
       total_planned,
       LAG(total_planned) OVER (
           ORDER BY row_num
       ) AS previous_value
FROM analytics_clean;

SELECT analysis_name,
       total_planned,
       AVG(total_planned) OVER (
           ORDER BY row_num
           ROWS BETWEEN 2 PRECEDING AND CURRENT ROW
       ) AS moving_average
FROM analytics_clean;

SELECT * FROM analytics_clean;

SHOW TABLES;
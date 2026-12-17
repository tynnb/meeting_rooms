BEGIN;
ALTER TABLE room ADD COLUMN cleanup int NOT NULL DEFAULT 15 CHECK(cleanup BETWEEN 0 AND 60); -- минуты на уборку
UPDATE room SET cleanup=30 WHERE capacity>=9; -- для больших комнат больше времени
COMMIT;

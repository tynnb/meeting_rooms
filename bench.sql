\set ON_ERROR_STOP on
\if :{?n}
\else
\set n 150000
\endif

CREATE TEMP TABLE events AS SELECT i AS id,1+i%4000 AS employee_id,1+i%97 AS room_id,
 timestamp '2025-01-01 08:00'+(i/970)*interval '1 day'+(i/97%10)*interval '1 hour' AS starts,
 i%17=0 AS cancelled FROM generate_series(1,:n) i;
CREATE TEMP TABLE movements AS SELECT id,starts-interval '1 day' AS paid_at,900::numeric AS value FROM events;
ANALYZE events;
ANALYZE movements;

PREPARE person AS SELECT * FROM events WHERE employee_id=22 ORDER BY starts DESC LIMIT 10;
PREPARE schedule AS SELECT room_id,count(*) FROM events WHERE NOT cancelled
 AND starts>='2025-03-15' AND starts<'2025-03-16' GROUP BY room_id;
PREPARE revenue AS SELECT sum(value) FROM movements WHERE paid_at>='2025-03-15' AND paid_at<'2025-03-16';
EXPLAIN (ANALYZE,BUFFERS) EXECUTE person;
EXPLAIN (ANALYZE,BUFFERS) EXECUTE schedule;
EXPLAIN (ANALYZE,BUFFERS) EXECUTE revenue;
DEALLOCATE person;
DEALLOCATE schedule;
DEALLOCATE revenue;

CREATE INDEX personal ON events(employee_id,starts DESC);
CREATE INDEX schedule_start ON events(starts);
CREATE INDEX by_date ON movements(paid_at);
PREPARE person AS SELECT * FROM events WHERE employee_id=22 ORDER BY starts DESC LIMIT 10;
PREPARE schedule AS SELECT room_id,count(*) FROM events WHERE NOT cancelled
 AND starts>='2025-03-15' AND starts<'2025-03-16' GROUP BY room_id;
PREPARE revenue AS SELECT sum(value) FROM movements WHERE paid_at>='2025-03-15' AND paid_at<'2025-03-16';

EXPLAIN (ANALYZE,BUFFERS) EXECUTE person;
EXPLAIN (ANALYZE,BUFFERS) EXECUTE schedule;
EXPLAIN (ANALYZE,BUFFERS) EXECUTE revenue;

SELECT pg_size_pretty(pg_relation_size('personal')+pg_relation_size('schedule_start')+pg_relation_size('by_date'));

CREATE TEMP TABLE plain_events AS SELECT * FROM events;
CREATE TEMP TABLE indexed_events AS SELECT * FROM events;
CREATE INDEX ON indexed_events(employee_id,starts DESC);
CREATE INDEX ON indexed_events(starts);
ANALYZE plain_events;
ANALYZE indexed_events;

EXPLAIN (ANALYZE,BUFFERS) INSERT INTO plain_events SELECT id+:n,employee_id,room_id,starts+interval '1 year',cancelled FROM events WHERE id<=10000;
EXPLAIN (ANALYZE,BUFFERS) INSERT INTO indexed_events SELECT id+:n,employee_id,room_id,starts+interval '1 year',cancelled FROM events WHERE id<=10000;
EXPLAIN (ANALYZE,BUFFERS) UPDATE plain_events SET starts=starts+interval '5 minutes' WHERE id BETWEEN 1 AND 10000;
EXPLAIN (ANALYZE,BUFFERS) UPDATE indexed_events SET starts=starts+interval '5 minutes' WHERE id BETWEEN 1 AND 10000;
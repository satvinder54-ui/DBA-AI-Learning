-- Oracle DBA Health Check Script
--
-- This script performs a basic health check for:
-- 1. Tablespace utilization
-- 2. Invalid objects
-- 3. Blocking sessions
-- 4. Long running sessions

-- 1) Tablespace utilization for permanent tablespaces.
--    Shows total size, free space, used space, and percentage used.
SELECT df.tablespace_name,
       ROUND(SUM(df.bytes) / 1024 / 1024, 2) AS total_mb,
       ROUND(SUM(NVL(fs.bytes, 0)) / 1024 / 1024, 2) AS free_mb,
       ROUND((SUM(df.bytes) - SUM(NVL(fs.bytes, 0))) / SUM(df.bytes) * 100, 2) AS pct_used,
       ROUND(SUM(NVL(fs.bytes, 0)) / SUM(df.bytes) * 100, 2) AS pct_free
FROM dba_data_files df
LEFT JOIN (
    SELECT tablespace_name, SUM(bytes) AS bytes
    FROM dba_free_space
    GROUP BY tablespace_name
) fs ON df.tablespace_name = fs.tablespace_name
GROUP BY df.tablespace_name
ORDER BY pct_used DESC;

-- 1a) Temporary tablespace utilization.
--     Shows temporary tablespace size, used space, and percent used.
SELECT t.tablespace_name,
       ROUND(SUM(t.bytes) / 1024 / 1024, 2) AS total_mb,
       ROUND(SUM(NVL(ft.bytes, 0)) / 1024 / 1024, 2) AS used_mb,
       ROUND(SUM(NVL(ft.bytes, 0)) / SUM(t.bytes) * 100, 2) AS pct_used
FROM dba_temp_files t
LEFT JOIN (
    SELECT tablespace_name, SUM(blocks * value) AS bytes
    FROM v$temp_space_header
    GROUP BY tablespace_name
) ft ON t.tablespace_name = ft.tablespace_name
GROUP BY t.tablespace_name
ORDER BY pct_used DESC;

-- 2) Invalid objects.
--    Lists schema objects that are currently invalid and may need recompilation.
SELECT owner,
       object_name,
       object_type,
       created,
       last_ddl_time,
       status
FROM dba_objects
WHERE status = 'INVALID'
ORDER BY owner, object_type, object_name;

-- 3) Blocking sessions.
--    Shows sessions that are blocking other sessions and the blocked sessions.
SELECT bs.sid AS blocking_sid,
       bs.serial# AS blocking_serial,
       bs.username AS blocking_user,
       bs.program AS blocking_program,
       hs.sid AS blocked_sid,
       hs.serial# AS blocked_serial,
       hs.username AS blocked_user,
       hs.program AS blocked_program,
       l1.id1,
       l1.id2,
       l1.type,
       l1.lmode,
       l2.request,
       l1.ctime
FROM v$lock l1
JOIN v$session bs ON l1.sid = bs.sid
JOIN v$lock l2 ON l1.id1 = l2.id1
               AND l1.id2 = l2.id2
               AND l1.type = l2.type
JOIN v$session hs ON l2.sid = hs.sid
WHERE l1.block = 1
  AND l2.request > 0
ORDER BY bs.sid, hs.sid;

-- 4) Long running sessions.
--    Shows active sessions that have been running for a long time.
--    Adjust the threshold in minutes as needed (currently 10 minutes = 600 seconds).
SELECT s.sid,
       s.serial#,
       s.username,
       s.program,
       s.machine,
       s.status,
       s.sql_id,
       ROUND(s.last_call_et / 60, 2) AS minutes_running,
       SUBSTR(q.sql_text, 1, 200) AS sql_text
FROM v$session s
LEFT JOIN v$sql q ON s.sql_id = q.sql_id
WHERE s.status = 'ACTIVE'
  AND s.last_call_et >= 600
ORDER BY s.last_call_et DESC;
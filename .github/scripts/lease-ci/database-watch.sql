SELECT json_build_object(
    'time', clock_timestamp(),
    'activity', COALESCE(json_agg(row_to_json(a)), '[]'::json)
)
FROM (
    SELECT pid, application_name, client_addr, state, xact_start, query_start,
           wait_event_type, wait_event, pg_blocking_pids(pid) AS blockers,
           left(query, 300) AS query
    FROM pg_stat_activity
    WHERE datname = current_database()
      AND pid <> pg_backend_pid()
      AND (state <> 'idle' OR wait_event_type = 'Lock')
) a;
\watch 1

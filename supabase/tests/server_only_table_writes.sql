-- ============================================================================
-- Tests for 20261226110000_server_only_table_writes.sql
--   * anon і authenticated не мають права запису в жодну таблицю чи колонку public — і в нову таблицю теж;
--   * ключі на людину, точку, ділянку й похід, що каскадно видаляються або обнуляються, мають індекс.
-- ============================================================================

BEGIN;

CREATE TABLE public.zz_future_table (id BIGSERIAL PRIMARY KEY, note TEXT);

DO $$
DECLARE bad TEXT;
BEGIN
  SELECT string_agg(DISTINCT c.relname || '.' || r || '.' || p, ', ') INTO bad
  FROM pg_class c, unnest(ARRAY['anon', 'authenticated']) r, unnest(ARRAY['INSERT', 'UPDATE', 'DELETE', 'TRUNCATE']) p
  WHERE c.relnamespace = 'public'::regnamespace AND c.relkind IN ('r', 'p', 'v', 'm', 'f')
    AND (has_table_privilege(r, c.oid, p)
         OR (p IN ('INSERT', 'UPDATE') AND has_any_column_privilege(r, c.oid, p)))
    AND NOT EXISTS (SELECT 1 FROM pg_depend d WHERE d.objid = c.oid AND d.deptype = 'e'); -- таблиці розширень
  IF bad IS NOT NULL THEN RAISE EXCEPTION 'client roles can write: %', bad; END IF;

  IF has_sequence_privilege('authenticated', 'public.zz_future_table_id_seq', 'USAGE') IS DISTINCT FROM FALSE THEN
    RAISE EXCEPTION 'client roles can use new sequences';
  END IF;
  IF has_table_privilege('service_role', 'public.zz_future_table', 'INSERT') IS NOT TRUE THEN
    RAISE EXCEPTION 'service_role lost write access to new tables';
  END IF;
  IF has_table_privilege('authenticated', 'public.users', 'SELECT') IS NOT TRUE THEN
    RAISE EXCEPTION 'reading own profile row is gone';
  END IF;
  SELECT string_agg(p.oid::regprocedure::text, ', ') INTO bad FROM pg_proc p
  WHERE p.pronamespace = 'public'::regnamespace AND p.proname = 'upsert_gdd_state'
    AND has_function_privilege('authenticated', p.oid, 'EXECUTE');
  IF bad IS NOT NULL THEN RAISE EXCEPTION 'client roles can execute %', bad; END IF;
END $$;

DO $$
DECLARE bad TEXT;
BEGIN
  SELECT string_agg(k.conrelid::regclass || '.' || a.attname, ', ') INTO bad
  FROM pg_constraint k
  JOIN pg_attribute a ON a.attrelid = k.conrelid AND a.attnum = k.conkey[1]
  WHERE k.contype = 'f' AND k.connamespace = 'public'::regnamespace AND k.confdeltype IN ('c', 'n')
    AND k.confrelid IN ('auth.users'::regclass, 'public.users'::regclass, 'public.mushroom_picks'::regclass,
                        'public.analysis_areas'::regclass, 'public.hikes'::regclass)
    -- застарілий Наглядач v0 (BLK-009)
    AND k.conrelid NOT IN ('public.user_push_tokens'::regclass, 'public.guardian_push_tokens'::regclass)
    AND NOT EXISTS (
      SELECT 1 FROM pg_index i WHERE i.indrelid = k.conrelid AND i.indkey[0] = k.conkey[1]
        -- частковий індекс годиться лише з умовою «цей ключ не NULL»
        AND (i.indpred IS NULL OR pg_get_expr(i.indpred, i.indrelid) = '(' || quote_ident(a.attname) || ' IS NOT NULL)'));
  IF bad IS NOT NULL THEN RAISE EXCEPTION 'foreign keys without an index: %', bad; END IF;
END $$;

ROLLBACK;

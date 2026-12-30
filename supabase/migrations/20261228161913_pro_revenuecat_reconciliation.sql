-- Stage 2. All billing coordination is server-only; no grants or sales seeded.
CREATE TABLE public.billing_settings (
  singleton boolean PRIMARY KEY CHECK (singleton),
  sales_enabled boolean NOT NULL DEFAULT false
);
INSERT INTO public.billing_settings(singleton) VALUES (true);
CREATE TABLE public.billing_sandbox_testers (
  user_id uuid PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE
);
CREATE TABLE public.billing_sync_jobs (
  user_id uuid PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
  next_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  lease_id uuid,
  lease_until timestamptz,
  failure_count int NOT NULL DEFAULT 0 CHECK (failure_count >= 0),
  CHECK ((lease_id IS NULL) = (lease_until IS NULL))
);
CREATE INDEX billing_sync_jobs_due_idx ON public.billing_sync_jobs(next_at);
-- Only outstanding work, not a permanent user-to-event log. Deleted on success/account deletion.
CREATE TABLE public.billing_event_targets (
  event_id text NOT NULL REFERENCES public.billing_events(event_id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  queued_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  PRIMARY KEY(event_id,user_id)
);
CREATE INDEX billing_event_targets_user_idx ON public.billing_event_targets(user_id,queued_at);
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['billing_settings','billing_sandbox_testers','billing_sync_jobs','billing_event_targets'] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY',t);
    EXECUTE format('REVOKE ALL ON public.%I FROM PUBLIC, anon, authenticated',t);
    EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON public.%I TO service_role',t);
  END LOOP;
END $$;

-- Registered guest check is fresh from DB; sandbox grants require explicit server-managed tester row.
CREATE OR REPLACE FUNCTION public.get_pro_features(p_user_id uuid)
RETURNS text[]
LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT CASE WHEN EXISTS (
    SELECT 1 FROM public.users u
    JOIN auth.users a ON a.id = u.id
    WHERE u.id = p_user_id AND NOT coalesce(a.is_anonymous, false)
      AND a.deleted_at IS NULL
      AND (public.level_of(u.rating, u.knowledge_certified_at IS NOT NULL) = 'master'
        OR EXISTS (
          SELECT 1 FROM public.entitlements e
          WHERE e.user_id = u.id
            AND (e.environment = 'production' OR (e.source = 'revenuecat' AND e.environment = 'sandbox'
              AND EXISTS (SELECT 1 FROM public.billing_sandbox_testers t WHERE t.user_id=u.id)))
            AND e.state IN ('active', 'grace_period')
            AND e.valid_until > clock_timestamp()
        ))
  ) THEN ARRAY['analysis_pro','forecast_extended','week_animation','wave_alerts',
                 'guardians_3','region_change_once','picks_pro_limit']::text[]
    ELSE ARRAY[]::text[] END;
$$;

-- Serializes event identity and queues only existing registered profiles.
CREATE FUNCTION public.enqueue_billing_event(p_event_id text,p_event_type text,p_environment text,p_event_at timestamptz,p_users uuid[])
RETURNS uuid[]
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_result text; v_ids uuid[];
BEGIN
  IF p_event_id IS NULL OR pg_catalog.length(p_event_id)>128 OR pg_catalog.cardinality(p_users)>50
    THEN RAISE EXCEPTION 'invalid billing event'; END IF;
  INSERT INTO public.billing_events(event_id,event_type,environment,event_at,result)
    VALUES(p_event_id,p_event_type,p_environment,p_event_at,'pending') ON CONFLICT DO NOTHING;
  SELECT result INTO v_result FROM public.billing_events WHERE event_id=p_event_id FOR UPDATE;
  IF v_result IN ('processed','ignored') THEN RETURN ARRAY[]::uuid[]; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.billing_event_targets WHERE event_id=p_event_id) THEN
    INSERT INTO public.billing_event_targets(event_id,user_id)
      SELECT p_event_id,u.id FROM public.users u JOIN auth.users a ON a.id=u.id
      WHERE u.id=ANY(p_users) AND NOT coalesce(a.is_anonymous,false) AND a.deleted_at IS NULL
      ON CONFLICT DO NOTHING;
  END IF;
  SELECT coalesce(array_agg(user_id ORDER BY user_id),ARRAY[]::uuid[]) INTO v_ids
    FROM public.billing_event_targets WHERE event_id=p_event_id;
  IF cardinality(v_ids)=0 THEN
    UPDATE public.billing_events SET result='ignored',processed_at=clock_timestamp(),error_code=NULL WHERE event_id=p_event_id;
    RETURN v_ids;
  END IF;
  INSERT INTO public.billing_sync_jobs(user_id,next_at)
    SELECT unnest(v_ids),clock_timestamp() ON CONFLICT(user_id)
    DO UPDATE SET next_at=least(public.billing_sync_jobs.next_at,EXCLUDED.next_at);
  RETURN v_ids;
END $$;

-- Short lease avoids concurrent upstream requests, stale responses and wedged workers.
CREATE FUNCTION public.claim_billing_sync(p_user_id uuid)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_token uuid := gen_random_uuid(); v_started timestamptz := clock_timestamp();
BEGIN
  IF NOT EXISTS(SELECT 1 FROM public.users u JOIN auth.users a ON a.id=u.id
    WHERE u.id=p_user_id AND NOT coalesce(a.is_anonymous,false) AND a.deleted_at IS NULL) THEN
    RETURN jsonb_build_object('status','not_registered');
  END IF;
  INSERT INTO public.billing_sync_jobs(user_id) VALUES(p_user_id) ON CONFLICT DO NOTHING;
  UPDATE public.billing_sync_jobs SET lease_id=v_token,lease_until=v_started+interval '65 seconds'
    WHERE user_id=p_user_id AND (lease_id IS NULL OR lease_until<=v_started);
  IF NOT FOUND THEN RETURN jsonb_build_object('status','busy'); END IF;
  RETURN jsonb_build_object('status','claimed','lease_id',v_token,
    'sandbox_allowed',EXISTS(SELECT 1 FROM public.billing_sandbox_testers WHERE user_id=p_user_id));
END $$;

-- A successful authoritative query and queue completion are atomic per user.
CREATE FUNCTION public.finish_billing_sync(p_user_id uuid,p_lease uuid,p_state text,p_valid_until timestamptz,p_will_renew boolean,p_product_id text,p_environment text)
RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_start timestamptz; v_events text[]; v_now timestamptz:=clock_timestamp();
BEGIN
  SELECT lease_until-interval '65 seconds' INTO v_start FROM public.billing_sync_jobs
    WHERE user_id=p_user_id AND lease_id=p_lease AND lease_until>v_now FOR UPDATE;
  IF NOT FOUND THEN RETURN false; END IF;
  IF NOT EXISTS(SELECT 1 FROM public.users u JOIN auth.users a ON a.id=u.id
    WHERE u.id=p_user_id AND NOT coalesce(a.is_anonymous,false) AND a.deleted_at IS NULL) THEN RETURN false; END IF;
  IF p_environment='sandbox' AND NOT EXISTS(SELECT 1 FROM public.billing_sandbox_testers WHERE user_id=p_user_id) THEN RETURN false; END IF;
  IF p_state IN ('active','grace_period') AND (p_valid_until IS NULL OR p_valid_until<=v_now) THEN RETURN false; END IF;
  -- Pending next payment is not affirmative revocation of a previously verified paid period.
  -- Keep the old duration (never extend it); retry promptly and let the DB clock expire it.
  IF p_state='pending' AND EXISTS(SELECT 1 FROM public.entitlements e
    WHERE e.user_id=p_user_id AND e.source='revenuecat' AND e.state IN ('active','grace_period')
      AND e.valid_until>v_now AND e.environment=p_environment) THEN
    UPDATE public.billing_sync_jobs SET lease_id=NULL,lease_until=NULL,next_at=v_now+interval '2 minutes'
      WHERE user_id=p_user_id;
    RETURN false;
  END IF;
  INSERT INTO public.entitlements(user_id,source,state,valid_until,will_renew,store,product_id,environment,last_reconciled_at)
    VALUES(p_user_id,'revenuecat',p_state,p_valid_until,p_will_renew,'play_store',p_product_id,p_environment,v_now)
    ON CONFLICT(user_id,source) DO UPDATE SET state=EXCLUDED.state,valid_until=EXCLUDED.valid_until,
      will_renew=EXCLUDED.will_renew,store=EXCLUDED.store,product_id=EXCLUDED.product_id,
      environment=EXCLUDED.environment,last_reconciled_at=EXCLUDED.last_reconciled_at;
  WITH done AS (DELETE FROM public.billing_event_targets WHERE user_id=p_user_id AND queued_at<=v_start RETURNING event_id)
    SELECT coalesce(array_agg(event_id),ARRAY[]::text[]) INTO v_events FROM done;
  -- Serialize completion of events involving multiple users; under READ COMMITTED the second command sees committed deletions.
  PERFORM 1 FROM public.billing_events WHERE event_id=ANY(v_events) ORDER BY event_id FOR UPDATE;
  UPDATE public.billing_events e SET result='processed',processed_at=v_now,error_code=NULL
    WHERE e.event_id=ANY(v_events) AND NOT EXISTS(SELECT 1 FROM public.billing_event_targets t WHERE t.event_id=e.event_id);
  UPDATE public.billing_sync_jobs SET lease_id=NULL,lease_until=NULL,failure_count=0,
    next_at=CASE
      WHEN EXISTS(SELECT 1 FROM public.billing_event_targets WHERE user_id=p_user_id) THEN v_now
      WHEN p_state IN ('active','grace_period') THEN least(v_now+interval '12 hours',greatest(v_now+interval '2 minutes',p_valid_until-interval '10 minutes'))
      WHEN p_state IN ('pending','account_hold') OR (p_valid_until IS NOT NULL AND p_valid_until>v_now-interval '1 day') THEN v_now+interval '2 minutes'
      WHEN p_state='paused' THEN v_now+interval '1 hour'
      ELSE v_now+interval '24 hours' END
    WHERE user_id=p_user_id;
  -- A free/long-expired customer needs no perpetual periodic polling. A webhook or user sync recreates work.
  IF p_state IN ('expired','revoked','refunded') AND (p_valid_until IS NULL OR p_valid_until<=v_now-interval '1 day')
    AND NOT EXISTS(SELECT 1 FROM public.billing_event_targets WHERE user_id=p_user_id) THEN
    DELETE FROM public.billing_sync_jobs WHERE user_id=p_user_id;
  END IF;
  RETURN true;
END $$;

CREATE FUNCTION public.fail_billing_sync(p_user_id uuid,p_lease uuid)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
BEGIN
  UPDATE public.billing_sync_jobs SET lease_id=NULL,lease_until=NULL,failure_count=least(failure_count+1,1000),
    next_at=clock_timestamp()+CASE
      WHEN EXISTS(SELECT 1 FROM public.billing_event_targets t WHERE t.user_id=p_user_id)
        OR EXISTS(SELECT 1 FROM public.entitlements e WHERE e.user_id=p_user_id AND e.source='revenuecat'
          AND e.valid_until>clock_timestamp()-interval '1 day')
      THEN interval '2 minutes'
      ELSE make_interval(mins=>least(360,2*(1<<least(failure_count,7)))) END
    WHERE user_id=p_user_id AND lease_id=p_lease;
  IF FOUND THEN
    UPDATE public.billing_events e SET result='failed',error_code='reconcile_unavailable'
    WHERE result NOT IN ('processed','ignored') AND EXISTS(
      SELECT 1 FROM public.billing_event_targets t WHERE t.event_id=e.event_id AND t.user_id=p_user_id);
  END IF;
END $$;

CREATE FUNCTION public.billing_due_users(p_limit int DEFAULT 12)
RETURNS uuid[]
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $$
DECLARE v_due uuid[];
BEGIN
  -- Deletion may cascade the last outstanding target. Keep no user identifiers in the journal.
  UPDATE public.billing_events e SET result='ignored',processed_at=clock_timestamp(),error_code=NULL
    WHERE result IN ('pending','failed') AND NOT EXISTS(SELECT 1 FROM public.billing_event_targets t WHERE t.event_id=e.event_id);
  -- A user who has no confirmed period and whose explicit sync repeatedly failed can try again later.
  -- Do not drop durable webhook targets or recently confirmed paid periods.
  DELETE FROM public.billing_sync_jobs j WHERE j.failure_count>=8 AND j.next_at<=clock_timestamp()
    AND (j.lease_until IS NULL OR j.lease_until<=clock_timestamp())
    AND NOT EXISTS(SELECT 1 FROM public.billing_event_targets t WHERE t.user_id=j.user_id)
    AND NOT EXISTS(SELECT 1 FROM public.entitlements e WHERE e.user_id=j.user_id AND e.source='revenuecat'
      AND e.valid_until>clock_timestamp()-interval '1 day');
  SELECT coalesce(array_agg(user_id),ARRAY[]::uuid[]) INTO v_due FROM (
    SELECT j.user_id FROM public.billing_sync_jobs j
      WHERE j.next_at<=clock_timestamp() AND (j.lease_until IS NULL OR j.lease_until<=clock_timestamp())
      ORDER BY j.next_at,j.user_id LIMIT greatest(1,least(p_limit,20))
  ) q;
  RETURN v_due;
END $$;

-- Aggregate monitoring only; no identifiers/receipt data in metrics or logs.
CREATE FUNCTION public.billing_health()
RETURNS jsonb LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
  SELECT jsonb_build_object(
    'pending_events',(SELECT count(*) FROM public.billing_events WHERE result IN ('pending','failed')),
    'older_than_10m',(SELECT count(*) FROM public.billing_event_targets WHERE queued_at<clock_timestamp()-interval '10 minutes'),
    'late_active',(SELECT count(*) FROM public.billing_sync_jobs j JOIN public.entitlements e ON e.user_id=j.user_id AND e.source='revenuecat'
      WHERE j.next_at<clock_timestamp()-interval '8 minutes' AND e.state IN ('active','grace_period')),
    'failing_jobs',(SELECT count(*) FROM public.billing_sync_jobs WHERE failure_count>=3)
  );
$$;

-- Status is derived from the same feature authority; exposes no event or receipt details.
CREATE FUNCTION public.get_billing_status(p_user_id uuid)
RETURNS jsonb
LANGUAGE sql VOLATILE SECURITY DEFINER SET search_path = ''
AS $$
  WITH profile AS (
    SELECT u.id,NOT coalesce(a.is_anonymous,false) AND a.deleted_at IS NULL AS registered,
           public.level_of(u.rating,u.knowledge_certified_at IS NOT NULL)='master' AS master
    FROM public.users u JOIN auth.users a ON a.id=u.id WHERE u.id=p_user_id
  ), rights AS (
    SELECT public.get_pro_features(p_user_id) AS features
  ), confirmed AS (
    SELECT e.* FROM public.entitlements e WHERE e.user_id=p_user_id
    AND (e.environment='production' OR (e.source='revenuecat' AND EXISTS(SELECT 1 FROM public.billing_sandbox_testers t WHERE t.user_id=p_user_id)))
    ORDER BY (e.state IN ('active','grace_period') AND e.valid_until>clock_timestamp()) DESC,
      e.valid_until DESC NULLS LAST LIMIT 1
  )
  SELECT jsonb_build_object('registered',p.registered,'is_pro',cardinality(r.features)>0,'features',r.features,
    'source',CASE WHEN p.registered AND p.master THEN 'rating' ELSE c.source END,
    'state',CASE WHEN p.registered AND p.master THEN 'active' WHEN c.state IN ('active','grace_period') AND c.valid_until<=clock_timestamp() THEN 'expired' ELSE coalesce(c.state,'expired') END,
    'valid_until',CASE WHEN p.registered AND p.master THEN NULL ELSE c.valid_until END,
    'will_renew',coalesce(c.will_renew,false),
    'sales_enabled',(SELECT sales_enabled FROM public.billing_settings WHERE singleton))
  FROM profile p CROSS JOIN rights r LEFT JOIN confirmed c ON p.registered;
$$;

REVOKE ALL ON FUNCTION public.enqueue_billing_event(text,text,text,timestamptz,uuid[]),public.claim_billing_sync(uuid),
  public.finish_billing_sync(uuid,uuid,text,timestamptz,boolean,text,text),public.fail_billing_sync(uuid,uuid),
  public.billing_due_users(int),public.get_billing_status(uuid),public.billing_health() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.enqueue_billing_event(text,text,text,timestamptz,uuid[]),public.claim_billing_sync(uuid),
  public.finish_billing_sync(uuid,uuid,text,timestamptz,boolean,text,text),public.fail_billing_sync(uuid,uuid),
  public.billing_due_users(int),public.get_billing_status(uuid),public.billing_health() TO service_role;

-- Same private pg_cron/pg_net pattern as photo cleanup. No external provider keys in SQL.
DO $$
BEGIN
  IF EXISTS(SELECT 1 FROM pg_extension WHERE extname='pg_cron') THEN
    PERFORM cron.schedule('billing-reconcile','*/2 * * * *',$job$
      SELECT net.http_post(
        url := cfg.url || '/functions/v1/v1-billing-reconcile',
        headers := jsonb_build_object('Content-Type','application/json','x-mr-server-key',cfg.service_key),
        body := '{}'::jsonb,timeout_milliseconds := 50000)
      FROM public.guardian_fn_config() cfg WHERE cfg.url IS NOT NULL AND cfg.service_key IS NOT NULL;
    $job$);
  END IF;
END $$;

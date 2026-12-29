-- Preserve only rights affirmatively confirmed by the provider.
CREATE OR REPLACE FUNCTION public.finish_billing_sync(p_user_id uuid,p_lease uuid,p_state text,p_valid_until timestamptz,p_will_renew boolean,p_product_id text,p_environment text)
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
  -- Only an affirmative provider snapshot grants rights. An inconclusive read
  -- uses fail_billing_sync instead and retains the prior confirmed end.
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

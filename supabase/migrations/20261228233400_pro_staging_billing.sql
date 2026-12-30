-- Isolated owner acceptance; production sale toggle remains off.
ALTER TABLE public.billing_settings ADD COLUMN sandbox_sales_enabled boolean NOT NULL DEFAULT false;
CREATE OR REPLACE FUNCTION public.get_billing_status(p_user_id uuid)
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
    'sales_enabled',(SELECT sales_enabled FROM public.billing_settings WHERE singleton),
    'sandbox_allowed',p.registered AND EXISTS(SELECT 1 FROM public.billing_sandbox_testers t WHERE t.user_id=p_user_id),
    'sandbox_purchase_enabled',p.registered AND EXISTS(SELECT 1 FROM public.billing_sandbox_testers t WHERE t.user_id=p_user_id)
      AND (SELECT sandbox_sales_enabled AND NOT sales_enabled FROM public.billing_settings WHERE singleton))
  FROM profile p CROSS JOIN rights r LEFT JOIN confirmed c ON p.registered;
$$;

-- Authoritative staging allowlist; used only by explicitly configured isolated Edge deployment.
CREATE FUNCTION public.billing_staging_users(p_users uuid[])
RETURNS uuid[] LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT coalesce(array_agg(t.user_id ORDER BY t.user_id),ARRAY[]::uuid[])
 FROM public.billing_sandbox_testers t JOIN auth.users a ON a.id=t.user_id
 JOIN public.users u ON u.id=t.user_id
 WHERE t.user_id=ANY(p_users) AND NOT coalesce(a.is_anonymous,false) AND a.deleted_at IS NULL;
$$;
REVOKE ALL ON FUNCTION public.billing_staging_users(uuid[]) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.billing_staging_users(uuid[]) TO service_role;

-- Filter before limiting the queue; revoked testers cannot starve active testers.
CREATE FUNCTION public.billing_due_staging_users(p_limit integer DEFAULT 12)
RETURNS uuid[] LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE due uuid[];
BEGIN
 -- Preserve the existing bounded cleanup logic; discard its unfiltered result.
 PERFORM public.billing_due_users(p_limit);
 SELECT coalesce(array_agg(q.user_id),ARRAY[]::uuid[]) INTO due FROM (
   SELECT j.user_id FROM public.billing_sync_jobs j
   JOIN public.billing_sandbox_testers t ON t.user_id=j.user_id
   JOIN auth.users a ON a.id=j.user_id
   WHERE NOT coalesce(a.is_anonymous,false) AND a.deleted_at IS NULL
     AND j.next_at<=clock_timestamp() AND (j.lease_until IS NULL OR j.lease_until<=clock_timestamp())
   ORDER BY j.next_at,j.user_id LIMIT greatest(1,least(p_limit,20))
 ) q;
 RETURN due;
END $$;
REVOKE ALL ON FUNCTION public.billing_due_staging_users(integer) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.billing_due_staging_users(integer) TO service_role;

-- Prefer current access first, then unresolved store status, then resolved history.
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
    ORDER BY (e.state IN ('active','grace_period') AND e.valid_until>clock_timestamp()) DESC NULLS LAST,
      (e.source='revenuecat' AND e.state IN ('pending','account_hold','paused')) DESC,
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

BEGIN;
INSERT INTO auth.users(id,email,is_anonymous) VALUES
 ('aff90000-0000-4000-8000-000000000001','stage-a@example.test',false),
 ('aff90000-0000-4000-8000-000000000002','stage-b@example.test',false),
 ('aff90000-0000-4000-8000-000000000003',NULL,true);
DO $$
DECLARE a uuid:='aff90000-0000-4000-8000-000000000001'; b uuid:='aff90000-0000-4000-8000-000000000002'; g uuid:='aff90000-0000-4000-8000-000000000003';
BEGIN
 INSERT INTO public.billing_sandbox_testers VALUES(a),(g);
 IF (public.get_billing_status(a)->>'sandbox_purchase_enabled')::boolean IS DISTINCT FROM false THEN RAISE EXCEPTION 'default'; END IF;
 UPDATE public.billing_settings SET sandbox_sales_enabled=true;
 IF (public.get_billing_status(a)->>'sandbox_purchase_enabled')::boolean IS DISTINCT FROM true
 OR (public.get_billing_status(a)->>'sales_enabled')::boolean IS DISTINCT FROM false
 OR (public.get_billing_status(b)->>'sandbox_purchase_enabled')::boolean IS DISTINCT FROM false
 OR (public.get_billing_status(g)->>'sandbox_purchase_enabled')::boolean IS DISTINCT FROM false
 OR public.billing_staging_users(ARRAY[a,b,g]) IS DISTINCT FROM ARRAY[a] THEN RAISE EXCEPTION 'allowlist'; END IF;
 INSERT INTO public.billing_sync_jobs(user_id,next_at) VALUES(a,clock_timestamp()-interval '1 min'),(b,clock_timestamp()-interval '2 min'),(g,clock_timestamp()-interval '3 min');
 IF public.billing_due_staging_users(1) IS DISTINCT FROM ARRAY[a] THEN RAISE EXCEPTION 'queue must filter before limit'; END IF;
 UPDATE public.billing_settings SET sales_enabled=true;
 IF (public.get_billing_status(a)->>'sandbox_purchase_enabled')::boolean IS DISTINCT FROM false THEN RAISE EXCEPTION 'mutually exclusive'; END IF;
 UPDATE public.billing_settings SET sales_enabled=false;
 DELETE FROM public.billing_sandbox_testers WHERE user_id=a;
 IF (public.get_billing_status(a)->>'sandbox_allowed')::boolean IS DISTINCT FROM false OR cardinality(public.billing_staging_users(ARRAY[a,b,g]))<>0 THEN RAISE EXCEPTION 'revoke'; END IF;
 IF has_function_privilege('authenticated','public.billing_staging_users(uuid[])','EXECUTE') IS DISTINCT FROM FALSE OR has_function_privilege('anon','public.billing_staging_users(uuid[])','EXECUTE') IS DISTINCT FROM FALSE
 OR has_function_privilege('authenticated','public.billing_due_staging_users(integer)','EXECUTE') IS DISTINCT FROM FALSE
 OR has_table_privilege('authenticated','public.billing_settings','UPDATE') IS DISTINCT FROM FALSE THEN RAISE EXCEPTION 'privilege'; END IF;
END $$;
ROLLBACK;

-- Multiple entitlement sources must not obscure unresolved billing status.
BEGIN;
INSERT INTO auth.users(id,email,is_anonymous)
VALUES ('aff21000-0000-4000-8000-000000000001','billing-status@example.test',false);
DO $$
DECLARE
 u CONSTANT uuid:='aff21000-0000-4000-8000-000000000001';
 s text;
 status jsonb;
BEGIN
 INSERT INTO public.entitlements(user_id,source,state,valid_until,environment)
 VALUES (u,'support','expired',clock_timestamp()-interval '1 day','production'),
        (u,'revenuecat','pending',NULL,'production');
 FOREACH s IN ARRAY ARRAY['pending','account_hold','paused'] LOOP
   UPDATE public.entitlements SET state=s WHERE user_id=u AND source='revenuecat';
   status:=public.get_billing_status(u);
   IF status->>'state' IS DISTINCT FROM s OR status->>'source' IS DISTINCT FROM 'revenuecat' OR (status->>'is_pro')::boolean IS DISTINCT FROM false
     THEN RAISE EXCEPTION 'FAIL unresolved billing status precedence'; END IF;
 END LOOP;
 -- A valid independent grant still grants Pro.
 UPDATE public.entitlements SET state='active',valid_until=clock_timestamp()+interval '1 day'
 WHERE user_id=u AND source='support';
 status:=public.get_billing_status(u);
 IF status->>'state' IS DISTINCT FROM 'active' OR status->>'source' IS DISTINCT FROM 'support' OR (status->>'is_pro')::boolean IS DISTINCT FROM true
   THEN RAISE EXCEPTION 'FAIL active support grant'; END IF;
 UPDATE public.entitlements SET state='expired',valid_until=clock_timestamp()-interval '1 day'
 WHERE user_id=u AND source='support';
 UPDATE public.users SET rating=1001,knowledge_certified_at=clock_timestamp() WHERE id=u;
 status:=public.get_billing_status(u);
 IF status->>'state' IS DISTINCT FROM 'active' OR status->>'source' IS DISTINCT FROM 'rating' OR (status->>'is_pro')::boolean IS DISTINCT FROM true
   THEN RAISE EXCEPTION 'FAIL Master grant'; END IF;
 UPDATE public.users SET rating=0,knowledge_certified_at=NULL WHERE id=u;
 FOREACH s IN ARRAY ARRAY['expired','revoked','refunded'] LOOP
   UPDATE public.entitlements SET state=s,valid_until=clock_timestamp() WHERE user_id=u AND source='revenuecat';
   status:=public.get_billing_status(u);
   IF status->>'state' IS DISTINCT FROM s OR status->>'source' IS DISTINCT FROM 'revenuecat' OR (status->>'is_pro')::boolean IS DISTINCT FROM false
     THEN RAISE EXCEPTION 'FAIL resolved billing status'; END IF;
 END LOOP;
 -- An unallowlisted sandbox status is not part of a production purchase decision.
 UPDATE public.entitlements SET state='pending',valid_until=NULL,environment='sandbox'
 WHERE user_id=u AND source='revenuecat';
 status:=public.get_billing_status(u);
 IF status->>'state' IS DISTINCT FROM 'expired' OR status->>'source' IS DISTINCT FROM 'support' OR (status->>'is_pro')::boolean IS DISTINCT FROM false
   THEN RAISE EXCEPTION 'FAIL sandbox isolation'; END IF;
 INSERT INTO public.billing_sandbox_testers(user_id) VALUES(u);
 status:=public.get_billing_status(u);
 IF status->>'state' IS DISTINCT FROM 'pending' OR status->>'source' IS DISTINCT FROM 'revenuecat' OR (status->>'is_pro')::boolean IS DISTINCT FROM false
   THEN RAISE EXCEPTION 'FAIL sandbox test status'; END IF;
 DELETE FROM public.billing_sandbox_testers WHERE user_id=u;
 UPDATE public.entitlements SET state='active',valid_until=clock_timestamp()+interval '1 day',environment='production'
 WHERE user_id=u AND source='revenuecat';
 status:=public.get_billing_status(u);
 IF status->>'state' IS DISTINCT FROM 'active' OR status->>'source' IS DISTINCT FROM 'revenuecat' OR (status->>'is_pro')::boolean IS DISTINCT FROM true
   THEN RAISE EXCEPTION 'FAIL active RevenueCat grant'; END IF;
END $$;
ROLLBACK;

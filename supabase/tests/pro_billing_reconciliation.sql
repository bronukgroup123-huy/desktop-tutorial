-- Synthetic billing fixtures, never a store/provider call.
BEGIN;
INSERT INTO auth.users(id,email,is_anonymous) VALUES
 ('aff20000-0000-4000-8000-000000000001','billing-a@example.test',false),
 ('aff20000-0000-4000-8000-000000000002','billing-b@example.test',false),
 ('aff20000-0000-4000-8000-000000000003',NULL,true);
DO $$
DECLARE
 a CONSTANT uuid:='aff20000-0000-4000-8000-000000000001';
 b CONSTANT uuid:='aff20000-0000-4000-8000-000000000002';
 g CONSTANT uuid:='aff20000-0000-4000-8000-000000000003';
 absent CONSTANT uuid:='aff20000-0000-4000-8000-000000000004';
 x uuid; y uuid; z uuid; event text:='fixture-event'; status jsonb;
 r text;
BEGIN
 IF (public.get_billing_status(a)->>'sales_enabled')::boolean OR (public.get_billing_status(a)->>'is_pro')::boolean THEN RAISE EXCEPTION 'default on'; END IF;
 IF public.claim_billing_sync(g)->>'status'<>'not_registered' OR public.claim_billing_sync(absent)->>'status'<>'not_registered' THEN RAISE EXCEPTION 'unknown account claimed'; END IF;
 IF public.enqueue_billing_event(event,'TRANSFER','production',now(),ARRAY[a,b,g,absent])<>ARRAY[a,b] THEN RAISE EXCEPTION 'known target filter'; END IF;
 x:=(public.claim_billing_sync(a)->>'lease_id')::uuid;
 IF x IS NULL OR public.claim_billing_sync(a)->>'status'<>'busy' THEN RAISE EXCEPTION 'lease'; END IF;
 y:=(public.claim_billing_sync(b)->>'lease_id')::uuid;
 IF public.finish_billing_sync(a,y,'active',now()+interval '1 day',true,'fixture','production') IS DISTINCT FROM FALSE THEN RAISE EXCEPTION 'foreign lease'; END IF;
 IF public.finish_billing_sync(a,x,'active',now()+interval '1 day',true,'fixture','sandbox') IS DISTINCT FROM FALSE THEN RAISE EXCEPTION 'sandbox granted'; END IF;
 IF public.finish_billing_sync(a,x,'active',now()+interval '1 day',true,'fixture','production') IS NOT TRUE THEN RAISE EXCEPTION 'finish'; END IF;
 IF cardinality(public.get_pro_features(a))<>13 OR (SELECT result FROM public.billing_events WHERE event_id=event)='processed' THEN RAISE EXCEPTION 'incomplete event'; END IF;
 IF public.finish_billing_sync(b,y,'expired',NULL,false,NULL,'production') IS NOT TRUE THEN RAISE EXCEPTION 'finish two'; END IF;
 IF (SELECT result FROM public.billing_events WHERE event_id=event)<>'processed'
 OR EXISTS(SELECT 1 FROM public.billing_event_targets WHERE event_id=event)
 OR cardinality(public.enqueue_billing_event(event,'TRANSFER','production',now(),ARRAY[a,b]))<>0 THEN RAISE EXCEPTION 'event idempotency'; END IF;
 x:=(public.claim_billing_sync(a)->>'lease_id')::uuid;
 -- An inconclusive provider failure preserves access; a successful negative snapshot does not.
 PERFORM public.fail_billing_sync(a,x);
 IF cardinality(public.get_pro_features(a))<>13 THEN RAISE EXCEPTION 'failure removed paid access'; END IF;
 FOREACH r IN ARRAY ARRAY['fixture','other-product'] LOOP
   x:=(public.claim_billing_sync(a)->>'lease_id')::uuid;
   IF public.finish_billing_sync(a,x,'active',now()+interval '1 day',true,'fixture','production') IS NOT TRUE THEN RAISE EXCEPTION 'paid setup'; END IF;
   x:=(public.claim_billing_sync(a)->>'lease_id')::uuid;
   IF public.finish_billing_sync(a,x,'pending',now()+interval '30 days',true,r,'production') IS NOT TRUE OR cardinality(public.get_pro_features(a))<>0 THEN RAISE EXCEPTION 'pending negative snapshot'; END IF;
 END LOOP;
 z:=(public.claim_billing_sync(a)->>'lease_id')::uuid;
 IF public.finish_billing_sync(a,x,'revoked',NULL,false,NULL,'production') IS DISTINCT FROM FALSE THEN RAISE EXCEPTION 'old lease wrote'; END IF;
 IF public.finish_billing_sync(a,z,'revoked',NULL,false,NULL,'production') IS NOT TRUE OR cardinality(public.get_pro_features(a))<>0 THEN RAISE EXCEPTION 'confirmed revoke'; END IF;
 INSERT INTO public.billing_sandbox_testers VALUES(b);
 y:=(public.claim_billing_sync(b)->>'lease_id')::uuid;
 IF public.finish_billing_sync(b,y,'active',now()+interval '1 day',false,'fixture','sandbox') IS NOT TRUE OR cardinality(public.get_pro_features(b))<>13 THEN RAISE EXCEPTION 'allowed sandbox'; END IF;
 DELETE FROM public.billing_sandbox_testers WHERE user_id=b;
 IF cardinality(public.get_pro_features(b))<>0 THEN RAISE EXCEPTION 'sandbox removal'; END IF;
 FOR r IN SELECT unnest(ARRAY['anon','authenticated']) LOOP
   IF has_table_privilege(r,'public.billing_settings','SELECT') IS DISTINCT FROM FALSE OR has_table_privilege(r,'public.billing_sync_jobs','INSERT') IS DISTINCT FROM FALSE OR has_table_privilege(r,'public.billing_sandbox_testers','INSERT') IS DISTINCT FROM FALSE OR has_table_privilege(r,'public.billing_event_targets','SELECT') IS DISTINCT FROM FALSE OR has_function_privilege(r,'public.claim_billing_sync(uuid)','EXECUTE') IS DISTINCT FROM FALSE OR has_function_privilege(r,'public.finish_billing_sync(uuid,uuid,text,timestamptz,boolean,text,text)','EXECUTE') IS DISTINCT FROM FALSE THEN RAISE EXCEPTION 'client privileges'; END IF;
 END LOOP;
END $$;
ROLLBACK;

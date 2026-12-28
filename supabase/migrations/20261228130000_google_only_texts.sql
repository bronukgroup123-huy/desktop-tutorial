-- ============================================================================
-- Вхід є лише через Google (кнопки «через Apple» в застосунку більше немає): тексти для гостя кажуть те саме.
-- У функціях міняється тільки фраза; права на них і решта коду лишаються.
-- ============================================================================

DO $$
DECLARE f REGPROCEDURE;
BEGIN
  FOR f IN
    SELECT p.oid::regprocedure FROM pg_catalog.pg_proc p
    WHERE p.pronamespace = 'public'::regnamespace AND p.proname IN ('quiz_start', 'certificate_reward', 'cat_gift')
      AND p.prosrc LIKE '%через Google або Apple%'
  LOOP
    EXECUTE replace(pg_get_functiondef(f), 'через Google або Apple', 'через Google');
  END LOOP;
END $$;

UPDATE public.quiz_questions
SET explanation = replace(explanation, 'через Google або Apple', 'через Google')
WHERE explanation LIKE '%через Google або Apple%';

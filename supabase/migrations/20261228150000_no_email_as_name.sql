-- ============================================================================
-- Email не стає ім'ям профілю. Коли вхід не передав імені, ставили email, а ім'я бачать друзі й Наглядачі.
-- Тепер ім'я порожнє, доки людина не впише його сама (застосунок просить про це після входу).
-- Наявні профілі, де ім'я — це email, очищуємо; сам email лишається в users.email, його бачить лише власник.
-- ============================================================================

CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.users (id, email, name)
  VALUES (NEW.id, NEW.email, NULLIF(NEW.raw_user_meta_data ->> 'name', NEW.email))
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

UPDATE public.users SET name = NULL WHERE name = email;

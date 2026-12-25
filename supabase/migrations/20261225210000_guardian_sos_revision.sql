-- AUD-001. Одна редакція на цикл SOS. Скасування змінює її в тій самій
-- операції, тож повтор попереднього SOS не відкриває тривогу знову.
ALTER TABLE public.hikes
  ADD COLUMN sos_revision integer NOT NULL DEFAULT 0 CHECK (sos_revision >= 0);

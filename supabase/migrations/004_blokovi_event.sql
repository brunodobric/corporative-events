-- 004_blokovi_event.sql: blokovi za paket Event (agenda, govornici, česta pitanja, galerija).
-- Pokreni jednom u Supabase SQL Editoru.
--
-- Sadržaj tih blokova je lista stavki (sadrzaj.stavke), pa je dopuštena veličina sadržaja veća.
-- Slike se spremaju u Cloudflare R2 (Worker, binding SLIKE), ne u bazu.

alter table public.blokovi drop constraint if exists blokovi_vrsta_check;
alter table public.blokovi add constraint blokovi_vrsta_check
  check (vrsta in ('naslovna', 'tekst', 'detalji', 'agenda', 'govornici', 'faq', 'galerija', 'registracija'));

alter table public.blokovi drop constraint if exists blokovi_sadrzaj_check;
alter table public.blokovi add constraint blokovi_sadrzaj_check
  check (jsonb_typeof(sadrzaj) = 'object' and char_length(sadrzaj::text) <= 100000);

notify pgrst, 'reload schema';

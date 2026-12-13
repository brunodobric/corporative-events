-- 005_checkin.sql: QR check-in na ulazu.
-- Pokreni jednom u Supabase SQL Editoru.
--
-- Svaki gost dobiva kod za ulaz (sudionici.checkin_kod). Gost ga vidi kao QR kod na svojoj osobnoj
-- poveznici. Kod nije token: s njim se ne može odgovarati u ime gosta, samo označiti dolazak, i to
-- samo prijavljena osoba koja vidi event (administrator, agencija ili klijent s pristupom).

alter table public.sudionici add column if not exists checkin_kod text unique
  default substr(replace(gen_random_uuid()::text, '-', ''), 1, 12);
alter table public.sudionici add column if not exists dosao_at timestamptz;
update public.sudionici set checkin_kod = substr(replace(gen_random_uuid()::text, '-', ''), 1, 12) where checkin_kod is null;
alter table public.sudionici alter column checkin_kod set not null;

grant select (checkin_kod, dosao_at) on public.sudionici to authenticated;

-- Osobna poveznica gosta: uz dosadašnje podatke i kod za ulaz.
create or replace function public.sudionik_po_tokenu(p_token text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'sudionik', jsonb_build_object(
      'email', s.email,
      'ime', s.ime,
      'prezime', s.prezime,
      'tvrtka', s.tvrtka,
      'jezik', s.jezik,
      'status', s.status,
      'odgovori', s.odgovori,
      'napomena', s.napomena,
      'email_potvrden', s.email_potvrden_at is not null,
      'checkin_kod', s.checkin_kod,
      'dosao', s.dosao_at is not null
    ),
    'event', public.event_podaci(e)
  )
  from public.sudionici s
  join public.eventi e on e.id = s.event_id
  where s.token = p_token and char_length(p_token) = 64 and e.allowed;
$$;

-- Gost po kodu s QR-a. Tko ne vidi event dobiva isti odgovor kao za nepostojeći kod.
create or replace function public.checkin_po_kodu(p_kod text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select jsonb_build_object(
      'id', s.id, 'event_id', s.event_id, 'event', e.naziv,
      'ime', s.ime, 'prezime', s.prezime, 'tvrtka', s.tvrtka, 'email', s.email,
      'status', s.status, 'dosao_at', s.dosao_at
    )
      from public.sudionici s
      join public.eventi e on e.id = s.event_id
     where s.checkin_kod = lower(trim(p_kod)) and public.vidi_event(s.event_id)
  ), jsonb_build_object('greska', 'nema'));
$$;

-- Označi dolazak (ili ga poništi). Vraća {dosao_at, ranije}: ranije = gost je već bio označen.
create or replace function public.checkin_oznaci(p_sudionik_id uuid, p_dosao boolean)
returns jsonb
language plpgsql
volatile
security definer
set search_path = ''
as $$
declare
  v_event uuid;
  v_ranije timestamptz;
  v_sada timestamptz;
begin
  select event_id, dosao_at into v_event, v_ranije from public.sudionici where id = p_sudionik_id for update;
  if v_event is null or not public.vidi_event(v_event) then
    return jsonb_build_object('greska', 'nema');
  end if;
  update public.sudionici
     set dosao_at = case when p_dosao then coalesce(dosao_at, now()) else null end
   where id = p_sudionik_id
  returning dosao_at into v_sada;
  return jsonb_build_object('dosao_at', v_sada, 'ranije', p_dosao and v_ranije is not null);
end;
$$;

revoke all on function public.checkin_po_kodu(text), public.checkin_oznaci(uuid, boolean) from public, anon, authenticated;
grant execute on function public.checkin_po_kodu(text), public.checkin_oznaci(uuid, boolean) to authenticated;

notify pgrst, 'reload schema';

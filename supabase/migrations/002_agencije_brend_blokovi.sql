-- 002_agencije_brend_blokovi.sql: agencije, brendovi, pristupi za pregled i microsite od blokova.
-- Pokreni jednom u Supabase SQL Editoru, pa se upiši kao administrator (naredba na dnu datoteke).
--
-- Model (odluka 12. 12. 2026.): evente slaže administrator (Bruno). Agencija i njezin klijent
-- dobivaju pristup samo za pregled gostiju, odgovora i check-ina, preko pozivnice e-poštom.
--
--   administratori  računi koji uređuju sve (upisuje se ručno)
--   agencije        kupci (event agencije), s podacima za R1 račun
--   brendovi        logo, boje i font; agencije ili klijenta agencije
--   pristupi        tko smije gledati: e-mail + agencija (svi njezini eventi) ili jedan event
--   blokovi         sadržaj microsita eventa, redom (naslovna, tekst, detalji, registracija)

-- ---------------------------------------------------------------------------
-- Administratori
-- ---------------------------------------------------------------------------

create table if not exists public.administratori (
  user_id uuid primary key references auth.users (id) on delete cascade
);
alter table public.administratori enable row level security;
revoke all on public.administratori from anon, authenticated;

create or replace function public.je_admin()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (select 1 from public.administratori where user_id = auth.uid());
$$;

-- E-mail prijavljenog korisnika (potvrđen pri prijavi), malim slovima.
create or replace function public.moj_email()
returns text
language sql
stable
set search_path = ''
as $$
  select lower(coalesce(auth.jwt() ->> 'email', ''));
$$;

-- ---------------------------------------------------------------------------
-- Agencije
-- ---------------------------------------------------------------------------

create table if not exists public.agencije (
  id uuid primary key default gen_random_uuid(),
  naziv text not null check (char_length(naziv) between 1 and 200),
  oib text not null default '' check (oib ~ '^([0-9]{11})?$'),
  adresa text not null default '' check (char_length(adresa) <= 300),
  kontakt_ime text not null default '' check (char_length(kontakt_ime) <= 120),
  kontakt_email text not null default '' check (char_length(kontakt_email) <= 254),
  telefon text not null default '' check (char_length(telefon) <= 40),
  napomena text not null default '' check (char_length(napomena) <= 2000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.agencije enable row level security;

drop trigger if exists agencije_updated_at on public.agencije;
create trigger agencije_updated_at before update on public.agencije
  for each row execute function public.postavi_updated_at();

-- ---------------------------------------------------------------------------
-- Brendovi
-- ---------------------------------------------------------------------------

create table if not exists public.brendovi (
  id uuid primary key default gen_random_uuid(),
  -- Brend agencije ili njezina klijenta. Bez agencije: izravni klijent.
  agencija_id uuid references public.agencije (id) on delete cascade,
  naziv text not null check (char_length(naziv) between 1 and 200),
  logo_url text not null default '' check (logo_url = '' or (logo_url ~ '^https://' and char_length(logo_url) <= 1000)),
  boja_primarna text not null default '#1f3a5f' check (boja_primarna ~ '^#[0-9a-fA-F]{6}$'),
  boja_pozadina text not null default '#f6f7f9' check (boja_pozadina ~ '^#[0-9a-fA-F]{6}$'),
  boja_tekst text not null default '#1a1d21' check (boja_tekst ~ '^#[0-9a-fA-F]{6}$'),
  font text not null default 'sans' check (font in ('sans', 'serif', 'mono')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.brendovi enable row level security;
create index if not exists brendovi_agencija on public.brendovi (agencija_id);

drop trigger if exists brendovi_updated_at on public.brendovi;
create trigger brendovi_updated_at before update on public.brendovi
  for each row execute function public.postavi_updated_at();

-- ---------------------------------------------------------------------------
-- Eventi: agencija i brend
-- ---------------------------------------------------------------------------

alter table public.eventi add column if not exists agencija_id uuid references public.agencije (id) on delete set null;
alter table public.eventi add column if not exists brend_id uuid references public.brendovi (id) on delete set null;
alter table public.eventi alter column organizator_id drop not null;
create index if not exists eventi_agencija on public.eventi (agencija_id);

-- Tablica organizatori iz 001 se ne koristi: podaci za račun su sada u agencijama.
drop table if exists public.organizatori;

-- ---------------------------------------------------------------------------
-- Pristupi (pregled za agenciju ili klijenta)
-- ---------------------------------------------------------------------------

create table if not exists public.pristupi (
  id uuid primary key default gen_random_uuid(),
  email text not null check (char_length(email) <= 254 and email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  -- Točno jedno od dvoje: agencija (svi njezini eventi) ili jedan event (klijent).
  agencija_id uuid references public.agencije (id) on delete cascade,
  event_id uuid references public.eventi (id) on delete cascade,
  ime text not null default '' check (char_length(ime) <= 120),
  vrijedi_do timestamptz,
  created_at timestamptz not null default now(),
  check ((agencija_id is null) <> (event_id is null))
);
alter table public.pristupi enable row level security;
create unique index if not exists pristupi_agencija_email on public.pristupi (agencija_id, lower(email)) where agencija_id is not null;
create unique index if not exists pristupi_event_email on public.pristupi (event_id, lower(email)) where event_id is not null;
create index if not exists pristupi_email on public.pristupi (lower(email));

-- Smije li prijavljeni korisnik gledati event (administrator ili važeći pristup).
create or replace function public.vidi_event(p_event_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.je_admin() or exists (
    select 1
      from public.pristupi p
      join public.eventi e on e.id = p_event_id
     where lower(p.email) = public.moj_email()
       and public.moj_email() <> ''
       and (p.event_id = e.id or (p.agencija_id is not null and p.agencija_id = e.agencija_id))
       and (p.vrijedi_do is null or p.vrijedi_do > now())
  );
$$;

create or replace function public.vidi_agenciju(p_agencija_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select public.je_admin() or exists (
    select 1 from public.pristupi p
     where p.agencija_id = p_agencija_id
       and lower(p.email) = public.moj_email()
       and public.moj_email() <> ''
       and (p.vrijedi_do is null or p.vrijedi_do > now())
  );
$$;

-- ---------------------------------------------------------------------------
-- Blokovi microsita
-- ---------------------------------------------------------------------------

create table if not exists public.blokovi (
  id uuid primary key default gen_random_uuid(),
  event_id uuid not null references public.eventi (id) on delete cascade,
  vrsta text not null check (vrsta in ('naslovna', 'tekst', 'detalji', 'registracija')),
  redoslijed integer not null default 0,
  vidljiv boolean not null default true,
  -- Sadržaj po vrsti, tekstovi po jeziku, npr. {"naslov":{"hr":"…","en":"…"},"slika_url":"https://…"}
  sadrzaj jsonb not null default '{}'
    check (jsonb_typeof(sadrzaj) = 'object' and char_length(sadrzaj::text) <= 20000),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
alter table public.blokovi enable row level security;
create index if not exists blokovi_event on public.blokovi (event_id, redoslijed);

drop trigger if exists blokovi_updated_at on public.blokovi;
create trigger blokovi_updated_at before update on public.blokovi
  for each row execute function public.postavi_updated_at();

-- ---------------------------------------------------------------------------
-- Pravila pristupa (RLS)
-- Administrator uređuje sve. Agencija i klijent samo čitaju ono za što imaju pristup.
-- ---------------------------------------------------------------------------

drop policy if exists eventi_svoji on public.eventi;
drop policy if exists eventi_admin on public.eventi;
drop policy if exists eventi_pregled on public.eventi;
create policy eventi_admin on public.eventi for all to authenticated
  using ((select public.je_admin())) with check ((select public.je_admin()));
create policy eventi_pregled on public.eventi for select to authenticated
  using (public.vidi_event(id));

drop policy if exists sudionici_organizator on public.sudionici;
drop policy if exists sudionici_admin on public.sudionici;
drop policy if exists sudionici_pregled on public.sudionici;
create policy sudionici_admin on public.sudionici for all to authenticated
  using ((select public.je_admin())) with check ((select public.je_admin()));
create policy sudionici_pregled on public.sudionici for select to authenticated
  using (public.vidi_event(event_id));

drop policy if exists agencije_admin on public.agencije;
drop policy if exists agencije_pregled on public.agencije;
create policy agencije_admin on public.agencije for all to authenticated
  using ((select public.je_admin())) with check ((select public.je_admin()));
create policy agencije_pregled on public.agencije for select to authenticated
  using (public.vidi_agenciju(id));

drop policy if exists brendovi_admin on public.brendovi;
create policy brendovi_admin on public.brendovi for all to authenticated
  using ((select public.je_admin())) with check ((select public.je_admin()));

drop policy if exists pristupi_admin on public.pristupi;
drop policy if exists pristupi_svoji on public.pristupi;
create policy pristupi_admin on public.pristupi for all to authenticated
  using ((select public.je_admin())) with check ((select public.je_admin()));
create policy pristupi_svoji on public.pristupi for select to authenticated
  using (lower(email) = (select public.moj_email()) and (select public.moj_email()) <> '');

drop policy if exists blokovi_admin on public.blokovi;
drop policy if exists blokovi_pregled on public.blokovi;
create policy blokovi_admin on public.blokovi for all to authenticated
  using ((select public.je_admin())) with check ((select public.je_admin()));
create policy blokovi_pregled on public.blokovi for select to authenticated
  using (public.vidi_event(event_id));

-- Otključavanje (allowed) i dalje samo administrator ili SQL Editor.
create or replace function public.eventi_guard()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if auth.uid() is null or public.je_admin() then
    return new;
  end if;
  if tg_op = 'INSERT' then
    new.allowed := false;
  else
    new.allowed := old.allowed;
  end if;
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Dozvole za tablice
-- ---------------------------------------------------------------------------

revoke all on public.agencije, public.brendovi, public.pristupi, public.blokovi from anon;
grant select, insert, update, delete on public.agencije, public.brendovi, public.pristupi, public.blokovi to authenticated;

-- Token gosta (osobna poveznica) ne smije vidjeti nitko preko API-ja: agencija ili klijent bi se
-- inače mogli predstaviti kao gost. Pozivnice s tokenom šalje Worker preko funkcije s tajnom.
revoke select on public.sudionici from authenticated;
grant select (id, event_id, email, ime, prezime, tvrtka, jezik, izvor, status, odgovori, napomena,
              email_potvrden_at, odgovoreno_at, created_at, updated_at)
  on public.sudionici to authenticated;

-- ---------------------------------------------------------------------------
-- Javni podaci za goste: brend i blokovi
-- ---------------------------------------------------------------------------

create or replace function public.brend_podaci(p_brend_id uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'naziv', b.naziv,
    'logo_url', b.logo_url,
    'boja_primarna', b.boja_primarna,
    'boja_pozadina', b.boja_pozadina,
    'boja_tekst', b.boja_tekst,
    'font', b.font
  )
  from public.brendovi b where b.id = p_brend_id;
$$;

create or replace function public.event_podaci(e public.eventi)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'slug', e.slug,
    'naziv', e.naziv,
    'naziv_en', e.naziv_en,
    'opis', e.opis,
    'opis_en', e.opis_en,
    'jezici', to_jsonb(e.jezici),
    'pocetak', e.pocetak,
    'kraj', e.kraj,
    'mjesto', e.mjesto,
    'adresa', e.adresa,
    'pitanja', e.pitanja,
    'registracija_otvorena', e.registracija_otvorena,
    'rok_prijave', e.rok_prijave,
    'rok_prosao', e.rok_prijave is not null and e.rok_prijave < now(),
    'popunjeno', e.kapacitet is not null
      and (select count(*) from public.sudionici s where s.event_id = e.id and s.status = 'dolazi') >= e.kapacitet,
    'brend', public.brend_podaci(e.brend_id)
  );
$$;

-- Microsite: podaci eventa i vidljivi blokovi redom.
create or replace function public.event_javno(p_slug text)
returns jsonb
language sql
stable
security definer
set search_path = ''
as $$
  select public.event_podaci(e) || jsonb_build_object(
    'blokovi', coalesce((
      select jsonb_agg(jsonb_build_object('vrsta', b.vrsta, 'sadrzaj', b.sadrzaj) order by b.redoslijed, b.created_at)
        from public.blokovi b where b.event_id = e.id and b.vidljiv
    ), '[]'::jsonb)
  )
  from public.eventi e where e.slug = p_slug and e.allowed;
$$;

-- ---------------------------------------------------------------------------
-- Dozvole za funkcije
-- ---------------------------------------------------------------------------

revoke all on function
  public.je_admin(),
  public.moj_email(),
  public.vidi_event(uuid),
  public.vidi_agenciju(uuid),
  public.brend_podaci(uuid),
  public.event_podaci(public.eventi),
  public.event_javno(text),
  public.eventi_guard()
from public, anon, authenticated;

grant execute on function public.je_admin(), public.moj_email(), public.vidi_event(uuid), public.vidi_agenciju(uuid) to authenticated;
grant execute on function public.event_javno(text) to anon, authenticated;

notify pgrst, 'reload schema';

-- ---------------------------------------------------------------------------
-- Nakon pokretanja (jednom, ručno): upiši svoj račun kao administratora.
-- Račun mora postojati (prijava ili registracija na stranici). Zamijeni e-mail svojim.
--
--   insert into public.administratori (user_id)
--   select id from auth.users where lower(email) = lower('vas@email.hr')
--   on conflict do nothing;
-- ---------------------------------------------------------------------------

import type { SupabaseClient } from '@supabase/supabase-js';

// Učitavanje eventa za nadzornu ploču. RLS u bazi određuje vidi li ga korisnik.
export async function ucitajEvent(sb: SupabaseClient, id: string) {
  if (!/^[0-9a-f-]{36}$/.test(id)) return null;
  const { data } = await sb.from('eventi').select('*').eq('id', id).maybeSingle();
  return data as EventRed | null;
}

export type EventRed = {
  id: string;
  slug: string;
  naziv: string;
  naziv_en: string;
  opis: string;
  opis_en: string;
  jezici: string[];
  pocetak: string | null;
  kraj: string | null;
  mjesto: string;
  adresa: string;
  registracija_otvorena: boolean;
  kapacitet: number | null;
  rok_prijave: string | null;
  pitanja: unknown[];
  allowed: boolean;
  agencija_id: string | null;
  brend_id: string | null;
  // Od migracije 003 (prije nje undefined).
  mail_tekstovi?: Record<string, { naslov?: Record<string, string>; uvod?: Record<string, string> }>;
  podsjetnik_at?: string | null;
  follow_up_at?: string | null;
  odgovor_na?: string;
};

export const STATUS: Record<string, string> = { ceka: 'Čeka odgovor', dolazi: 'Dolazi', ne_dolazi: 'Ne dolazi' };

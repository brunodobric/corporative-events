import type { APIRoute } from 'astro';
import { STATUS, ucitajEvent } from '../../../lib/nadzorna';

// Izvoz gostiju u CSV (Excel ga otvara ispravno zbog BOM-a i točke-zareza). Isti filtri kao na popisu.
export const GET: APIRoute = async ({ params, locals, url }) => {
  const event = await ucitajEvent(locals.supabase, params.id ?? '');
  if (!event) return new Response('Nema eventa.', { status: 404 });

  const status = url.searchParams.get('status') ?? '';
  const upit = (stupci: string) => {
    let u = locals.supabase.from('sudionici').select(stupci).eq('event_id', event.id).order('created_at');
    if (status in STATUS) u = u.eq('status', status);
    return u;
  };
  const OSNOVNI = 'ime, prezime, tvrtka, email, jezik, izvor, status, odgovori, napomena, odgovoreno_at';
  // Stupac dosao_at postoji od migracije 005.
  let { data, error } = await upit(`${OSNOVNI}, dosao_at`);
  if (error) ({ data } = await upit(OSNOVNI));
  type Red = { ime: string; prezime: string; tvrtka: string; email: string; jezik: string; izvor: string; status: string; odgovori: unknown; napomena: string; odgovoreno_at: string | null; dosao_at?: string | null };
  const redoviBaze = (data ?? []) as unknown as Red[];

  const pitanja = (event.pitanja as { id: string; pitanje?: { hr?: string } }[]).filter((p) => p && typeof p.id === 'string');
  const polje = (v: unknown) => {
    const s = v == null ? '' : String(v);
    // Ćelije koje počinju s = + - @ Excel bi izvršio kao formulu.
    const sigurno = /^[=+\-@]/.test(s) ? `'${s}` : s;
    return `"${sigurno.replace(/"/g, '""')}"`;
  };
  const zaglavlje = ['Ime', 'Prezime', 'Tvrtka', 'E-mail', 'Jezik', 'Izvor', 'Stanje', ...pitanja.map((p) => p.pitanje?.hr || p.id), 'Napomena', 'Odgovoreno', 'Došao'];
  const redovi = redoviBaze.map((s) => {
    const o = (s.odgovori ?? {}) as Record<string, string>;
    return [s.ime, s.prezime, s.tvrtka, s.email, s.jezik, s.izvor, STATUS[s.status] ?? s.status, ...pitanja.map((p) => o[p.id] ?? ''), s.napomena, s.odgovoreno_at ?? '', s.dosao_at ?? ''];
  });
  const csv = '﻿' + [zaglavlje, ...redovi].map((r) => r.map(polje).join(';')).join('\r\n');
  return new Response(csv, {
    headers: {
      'Content-Type': 'text/csv; charset=utf-8',
      'Content-Disposition': `attachment; filename="gosti-${event.slug}.csv"`,
      'Cache-Control': 'no-store',
    },
  });
};

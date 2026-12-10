import { env } from 'cloudflare:workers';

// Varijable i tajne Workera (Cloudflare → Variables and Secrets, lokalno .dev.vars).
export function procitaj(ime: string): string {
  const v = (env as unknown as Record<string, unknown>)[ime];
  return typeof v === 'string' ? v.trim() : '';
}

// Uzimamo samo adresu projekta (https://xxxx.supabase.co), pa ne smeta ako je zalijepljen i nastavak /rest/v1/.
export function supabaseUrl(): string {
  try {
    return new URL(procitaj('SUPABASE_URL')).origin;
  } catch {
    return '';
  }
}

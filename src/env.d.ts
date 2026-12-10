/// <reference types="astro/client" />

declare namespace App {
  interface Locals {
    supabase: import('@supabase/supabase-js').SupabaseClient;
    // Prijavljeni organizator (samo na stranicama koje nisu za goste).
    user: import('@supabase/supabase-js').User | null;
    jezik: import('./lib/i18n').Jezik;
  }
}

// Minimalna deklaracija za Cloudflare Workers okruženje (varijable i bindinzi).
declare module 'cloudflare:workers' {
  export const env: Record<string, unknown>;
}

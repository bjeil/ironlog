import { createClient } from '@supabase/supabase-js';

/**
 * Supabase-klient for IronLog. URL og publishable anon key leses fra
 * miljøvariabler (VITE_SUPABASE_URL / VITE_SUPABASE_ANON_KEY, se .env.example)
 * og peker til SANDBOX-prosjektet som deles med belast.
 *
 * Alle IronLog-tabeller ligger i PostgreSQL-schemaet "ironlog" (ikke public),
 * satt via db.schema — så spørringene treffer riktig tabeller uten å
 * schema-kvalifisere hver enkelt. RLS (se supabase/schema.sql) sørger for at
 * hver bruker kun ser egne rader; anon-nøkkelen er offentlig by design.
 */

export const IRONLOG_SCHEMA = 'ironlog';

const SUPABASE_URL = import.meta.env.VITE_SUPABASE_URL;
const SUPABASE_ANON_KEY = import.meta.env.VITE_SUPABASE_ANON_KEY;

export function isSupabaseConfigured(): boolean {
  return Boolean(SUPABASE_URL && SUPABASE_ANON_KEY);
}

export const supabase = createClient(
  SUPABASE_URL ?? 'https://placeholder.supabase.co',
  SUPABASE_ANON_KEY ?? 'placeholder-anon-key',
  {
    db: { schema: IRONLOG_SCHEMA },
    auth: {
      persistSession: true,
      autoRefreshToken: true,
      storage: typeof window !== 'undefined' ? window.localStorage : undefined
    }
  }
);

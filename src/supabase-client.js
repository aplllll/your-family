import { createClient } from '@supabase/supabase-js';

const supabaseUrl = import.meta.env.VITE_SUPABASE_URL;
const supabaseAnonKey = import.meta.env.VITE_SUPABASE_ANON_KEY;

if (!supabaseUrl || !supabaseAnonKey) {
  const err = new Error(
    'VITE_SUPABASE_URL atau VITE_SUPABASE_ANON_KEY belum diisi di environment variables.'
  );
  window.familyBackendInitError = err;
  window.resolveFamilyBackend?.(null);
} else {
  const client = createClient(supabaseUrl, supabaseAnonKey);
  window.resolveFamilyBackend?.(client);
}
import { createClient } from '@supabase/supabase-js';

const supabaseUrl =
  import.meta.env.VITE_SUPABASE_URL || 'https://eqmnjxpahtoujiwmqdar.supabase.co';
const supabaseAnonKey =
  import.meta.env.VITE_SUPABASE_ANON_KEY || 'sb_publishable_RGbh4Nj4DMOkN_jgQIdzGg_wdLwfuD9';

if (!supabaseUrl || !supabaseAnonKey) {
  const err = new Error(
    'VITE_SUPABASE_URL atau VITE_SUPABASE_ANON_KEY belum diisi.'
  );
  window.familyBackendInitError = err;
  window.resolveFamilyBackend?.(null);
} else {
  const client = createClient(supabaseUrl, supabaseAnonKey);
  window.resolveFamilyBackend?.(client);
}

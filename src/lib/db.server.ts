import type { SupabaseClient } from '@supabase/supabase-js'
import type { Database } from './database-schema'

export type AdminClient = SupabaseClient<Database>

// Same privileged Cloud client, typed with the app's own schema description.
export async function getAdminClient(): Promise<AdminClient> {
  const { supabaseAdmin } = await import('@/integrations/supabase/client.server')
  return supabaseAdmin as unknown as AdminClient
}

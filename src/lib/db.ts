import type { SupabaseClient } from '@supabase/supabase-js'
import { supabase as cloudClient } from '@/integrations/supabase/client'
import type { Database } from './database-schema'

// Same Cloud client, typed with the app's own schema description.
export const supabase = cloudClient as unknown as SupabaseClient<Database>

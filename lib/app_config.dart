const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const supabaseAnonKey = String.fromEnvironment('SUPABASE_ANON_KEY');

final isSupabaseConfigured =
    supabaseUrl.isNotEmpty && supabaseAnonKey.isNotEmpty;

bool supabaseAvailable = false;

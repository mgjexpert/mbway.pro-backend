export interface AppConfig {
  port: number;
  supabaseUrl: string | null;
  supabasePublishableKey: string | null;
  allowedOrigin: string;
}
export function loadConfig(env: NodeJS.ProcessEnv = process.env): AppConfig {
  const rawPort = Number(env.PORT ?? 4000);
  const port = Number.isInteger(rawPort) && rawPort > 0 && rawPort <= 65535 ? rawPort : 4000;
  const url = env.SUPABASE_URL ?? env.NEXT_PUBLIC_SUPABASE_URL ?? null;
  const key = env.SUPABASE_PUBLISHABLE_KEY ?? env.NEXT_PUBLIC_SUPABASE_ANON_KEY ?? null;
  return { port, supabaseUrl: url ? url.replace(/\/$/, "") : null, supabasePublishableKey: key, allowedOrigin: env.MBWAY_APP_ORIGIN ?? "http://localhost:3000" };
}
export function hasSupabaseConfig(config: AppConfig): boolean {
  return Boolean(config.supabaseUrl && config.supabasePublishableKey);
}

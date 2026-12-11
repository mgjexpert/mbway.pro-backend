import type { AppConfig } from "./config.js";
export interface AuthUser { id: string; email?: string; email_confirmed_at?: string | null; user_metadata?: Record<string, unknown>; }
export interface AuthSession { access_token: string; refresh_token: string; expires_at?: number; token_type?: string; user: AuthUser; }
export class SupabaseError extends Error {
  constructor(message: string, public readonly status: number, public readonly code?: string) { super(message); this.name = "SupabaseError"; }
}
function authHeaders(config: AppConfig): HeadersInit {
  if (!config.supabaseUrl || !config.supabasePublishableKey) throw new SupabaseError("Authentication service is not configured.", 503);
  return { apikey: config.supabasePublishableKey, "content-type": "application/json" };
}
async function readJson(response: Response): Promise<Record<string, unknown>> {
  const data: unknown = await response.json().catch(() => ({}));
  return data && typeof data === "object" ? data as Record<string, unknown> : {};
}
async function authRequest(config: AppConfig, path: string, options: RequestInit = {}): Promise<Record<string, unknown>> {
  const headers = new Headers(authHeaders(config));
  new Headers(options.headers).forEach((value, key) => headers.set(key, value));
  const response = await fetch(`${config.supabaseUrl}/auth/v1/${path}`, { ...options, headers });
  const data = await readJson(response);
  if (!response.ok) {
    const message = typeof data.msg === "string" ? data.msg : typeof data.message === "string" ? data.message : "Authentication request failed.";
    throw new SupabaseError(message, response.status, typeof data.code === "string" ? data.code : undefined);
  }
  return data;
}
export async function signUp(config: AppConfig, input: { email: string; password: string; metadata: Record<string, unknown> }): Promise<{ user: AuthUser | null; session: AuthSession | null }> {
  const data = await authRequest(config, "signup", { method: "POST", body: JSON.stringify({ email: input.email, password: input.password, data: input.metadata }) });
  return { user: (data.user as AuthUser | undefined) ?? null, session: (data as unknown as { access_token?: string }).access_token ? data as unknown as AuthSession : null };
}
export async function signIn(config: AppConfig, email: string, password: string): Promise<AuthSession> {
  return await authRequest(config, "token?grant_type=password", { method: "POST", body: JSON.stringify({ email, password }) }) as unknown as AuthSession;
}
export async function getUser(config: AppConfig, accessToken: string): Promise<AuthUser> {
  return await authRequest(config, "user", { method: "GET", headers: { authorization: `Bearer ${accessToken}` } }) as unknown as AuthUser;
}
export async function getMerchantForUser(config: AppConfig, accessToken: string, userId: string): Promise<Record<string, unknown> | null> {
  if (!config.supabaseUrl || !config.supabasePublishableKey) throw new SupabaseError("Database service is not configured.", 503);
  const headers = { apikey: config.supabasePublishableKey, authorization: `Bearer ${accessToken}`, accept: "application/json" };
  const membershipUrl = new URL("/rest/v1/merchant_members", config.supabaseUrl);
  membershipUrl.searchParams.set("select", "merchant_id,role"); membershipUrl.searchParams.set("user_id", `eq.${userId}`); membershipUrl.searchParams.set("limit", "2");
  const membershipResponse = await fetch(membershipUrl, { headers });
  if (!membershipResponse.ok) throw new SupabaseError("Could not load merchant membership.", membershipResponse.status);
  const memberships: unknown = await membershipResponse.json();
  if (!Array.isArray(memberships) || memberships.length === 0) return null;
  if (memberships.length > 1) throw new SupabaseError("Select a merchant before continuing.", 409);
  const membership = memberships[0] as { merchant_id?: string; role?: string };
  if (!membership.merchant_id) return null;
  const merchantUrl = new URL("/rest/v1/merchants", config.supabaseUrl);
  merchantUrl.searchParams.set("select", "id,display_name,company_name,status,is_demo,tier_code,processing_enabled,created_at"); merchantUrl.searchParams.set("id", `eq.${membership.merchant_id}`); merchantUrl.searchParams.set("limit", "1");
  const merchantResponse = await fetch(merchantUrl, { headers });
  if (!merchantResponse.ok) throw new SupabaseError("Could not load merchant profile.", merchantResponse.status);
  const merchants: unknown = await merchantResponse.json();
  if (!Array.isArray(merchants) || merchants.length === 0) return null;
  return { ...(merchants[0] as Record<string, unknown>), member_role: membership.role ?? "VIEWER" };
}

export async function getPublicCatalog(config: AppConfig): Promise<Record<string, unknown>[]> {
  if (!config.supabaseUrl || !config.supabasePublishableKey) {
    throw new SupabaseError("Pricing service is not configured.", 503);
  }
  const url = new URL("/rest/v1/public_catalog", config.supabaseUrl);
  url.searchParams.set("select", "code,name,description,original_price_eur,current_price_eur,discount_percent,campaign_identifier,campaign_name,starts_at,ends_at");
  url.searchParams.set("order", "code.asc");
  const response = await fetch(url, {
    headers: { apikey: config.supabasePublishableKey, accept: "application/json" },
    cache: "no-store",
  });
  if (!response.ok) throw new SupabaseError("Could not load public pricing catalog.", response.status);
  const data: unknown = await response.json();
  if (!Array.isArray(data)) throw new SupabaseError("Pricing catalog response is invalid.", 502);
  return data as Record<string, unknown>[];
}

export async function callRpc(
  config: AppConfig,
  accessToken: string,
  functionName: string,
  args: Record<string, unknown>,
): Promise<unknown> {
  if (!config.supabaseUrl || !config.supabasePublishableKey) {
    throw new SupabaseError("Database service is not configured.", 503);
  }
  if (!/^[a-z_]+$/.test(functionName)) throw new SupabaseError("Invalid database operation.", 400);
  const response = await fetch(`${config.supabaseUrl}/rest/v1/rpc/${functionName}`, {
    method: "POST",
    headers: {
      apikey: config.supabasePublishableKey,
      authorization: `Bearer ${accessToken}`,
      "content-type": "application/json",
      accept: "application/json",
    },
    body: JSON.stringify(args),
    cache: "no-store",
  });
  const data = await readJson(response);
  if (!response.ok) {
    const message = typeof data.message === "string" ? data.message : "Database operation failed.";
    throw new SupabaseError(message, response.status, typeof data.code === "string" ? data.code : undefined);
  }
  return data;
}

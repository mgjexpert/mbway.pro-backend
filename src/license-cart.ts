export type CartItem = { tier_code: string; quantity: number };
export const MAX_LICENSE_UNITS = 20;
export function parseCart(value: unknown): CartItem[] {
  if (!Array.isArray(value) || value.length === 0 || value.length > MAX_LICENSE_UNITS) throw new Error("INVALID_CART");
  const quantities = new Map<string,number>();
  let total = 0;
  for (const entry of value) {
    if (!entry || typeof entry !== "object" || Array.isArray(entry)) throw new Error("INVALID_CART");
    const item = entry as Record<string,unknown>;
    if (typeof item.tier_code !== "string" || typeof item.quantity !== "number") throw new Error("INVALID_CART");
    const code = item.tier_code.trim().toUpperCase();
    const quantity = item.quantity;
    if (!/^[A-Z0-9_]{3,40}$/.test(code) || !Number.isSafeInteger(quantity) || quantity < 1 || quantity > MAX_LICENSE_UNITS) throw new Error("INVALID_CART");
    total += quantity;
    if (total > MAX_LICENSE_UNITS) throw new Error("INVALID_QUANTITY");
    quantities.set(code,(quantities.get(code) ?? 0)+quantity);
  }
  return Array.from(quantities,([tier_code,quantity])=>({tier_code,quantity})).sort((a,b)=>a.tier_code.localeCompare(b.tier_code));
}
export function isCheckoutId(value:unknown): value is string {
  return typeof value==="string" && /^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/i.test(value);
}
export function normalizeCpf(value:unknown):string|null {
  if(typeof value!=="string" || !/^[0-9.\-\s]+$/.test(value)) return null;
  const digits=value.replace(/\D/g,"");
  if(!/^\d{11}$/.test(digits) || /^(\d)\1{10}$/.test(digits)) return null;
  for(const length of [9,10]){
    let sum=0;
    for(let i=0;i<length;i++) sum+=Number(digits[i])*(length+1-i);
    const check=(sum*10)%11;
    if(Number(digits[length])!==(check===10?0:check)) return null;
  }
  return digits;
}

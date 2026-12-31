// Перед пакуванням для магазину: у застосунок ідуть лише публічний ключ і адреса того самого проєкту Supabase.
// Значення ніколи не друкуємо.
import { pathToFileURL } from "node:url";

function claims(token) {
  try {
    return JSON.parse(Buffer.from(token.split(".")[1], "base64url").toString("utf8"));
  } catch {
    return null;
  }
}

/** Пояснення помилки або `null`. */
export function storeConfigError({ url, key }) {
  const ref = /^https:\/\/([a-z0-9]{20})\.supabase\.co$/.exec(url ?? "")?.[1];
  if (!ref) return "SUPABASE_URL must be https://<project>.supabase.co";
  if (/^sb_publishable_[A-Za-z0-9_-]{20,}$/.test(key ?? "")) return null;
  // Старий формат: публічний лише з роллю anon і від цього ж проєкту.
  if (/^eyJ[\w-]+\.eyJ[\w-]+\.[\w-]+$/.test(key ?? "")) {
    const c = claims(key);
    if (c?.role === "anon" && c.ref === ref) return null;
  }
  return "SUPABASE_PUBLISHABLE_KEY must be the public client key of the same project";
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
  const error = storeConfigError({ url: process.env.SUPABASE_URL, key: process.env.SUPABASE_PUBLISHABLE_KEY });
  if (error) {
    console.error(`::error::${error}`);
    process.exit(1);
  }
  console.log("Store Supabase configuration is public-only");
}

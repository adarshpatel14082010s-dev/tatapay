import { getAdminClient } from "./db.server";
import { platformSettingsSchema } from "./platform-settings";

const CACHE_KEY = "tatapay:public-app-settings:v1";
const CACHE_TTL_SECONDS = 30;
let warnedRedisUnavailable = false;

type RedisConfig = {
  url: string;
  token: string;
};

function getRedisConfig(): RedisConfig | null {
  const url = process.env["UPSTASH_REDIS_REST_URL"]?.trim();
  const token = process.env["UPSTASH_REDIS_REST_TOKEN"]?.trim();

  if (!url && !token) {
    if (!warnedRedisUnavailable) {
      console.warn(
        "Upstash Redis is not configured; loading public app settings directly from Supabase.",
      );
      warnedRedisUnavailable = true;
    }
    return null;
  }
  if (!url || !token) {
    throw new Error("Configure both UPSTASH_REDIS_REST_URL and UPSTASH_REDIS_REST_TOKEN.");
  }

  const parsedUrl = new URL(url);
  if (parsedUrl.protocol !== "https:") {
    throw new Error("UPSTASH_REDIS_REST_URL must use HTTPS.");
  }

  return { url: parsedUrl.href.replace(/\/+$/, ""), token };
}

async function redisCommand(config: RedisConfig, command: string[]): Promise<unknown> {
  const response = await fetch(config.url, {
    method: "POST",
    headers: {
      Authorization: `Bearer ${config.token}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify(command),
  });
  if (!response.ok) {
    throw new Error(`Upstash Redis returned HTTP ${response.status}.`);
  }

  const payload: unknown = await response.json();
  if (typeof payload !== "object" || payload === null || !("result" in payload)) {
    throw new Error("Upstash Redis returned an invalid response.");
  }
  if ("error" in payload && payload.error) {
    throw new Error(`Upstash Redis command failed: ${String(payload.error)}`);
  }
  return payload.result;
}

async function loadFromSupabase() {
  const { data, error } = await (await getAdminClient()).rpc("get_public_app_settings");
  if (error) throw error;

  const parsed = platformSettingsSchema.safeParse(data);
  if (!parsed.success) {
    throw new Error("Supabase returned invalid public app settings.");
  }
  return parsed.data;
}

export async function loadPublicAppSettings() {
  const config = getRedisConfig();
  if (!config) return loadFromSupabase();

  try {
    const cached = await redisCommand(config, ["GET", CACHE_KEY]);
    if (typeof cached === "string") {
      try {
        const parsed = platformSettingsSchema.safeParse(JSON.parse(cached));
        if (parsed.success) return parsed.data;
        console.error("Upstash Redis contained invalid cached app settings.");
      } catch (error) {
        console.error("Could not parse cached app settings from Upstash Redis.", error);
      }
    }
  } catch (error) {
    console.error(
      "Could not read public app settings from Upstash Redis; loading from Supabase.",
      error,
    );
  }

  const settings = await loadFromSupabase();
  try {
    await redisCommand(config, [
      "SET",
      CACHE_KEY,
      JSON.stringify(settings),
      "EX",
      String(CACHE_TTL_SECONDS),
    ]);
  } catch (error) {
    console.error("Could not cache public app settings in Upstash Redis.", error);
  }
  return settings;
}

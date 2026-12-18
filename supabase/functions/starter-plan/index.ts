// starter-plan — generates the personalized 28-day workout + meal plan on the
// server, so a plan is finished even when the app is minimized or closed.
//
// Two ways in (verify_jwt is off; the request path checks the JWT itself):
//   POST {"force"?: bool, "start_date"?: "YYYY-MM-DD", "weight_unit"?: "kg"|"lb"}
//        with a user JWT
//        Queues the caller's plan and starts it at once. Answers 202 at once;
//        the work continues in the background (EdgeRuntime.waitUntil).
//   POST {"source":"cron"} (pg_cron, every minute)
//        Claims plans that are 'requested', or stuck in 'generating' (an app
//        that was closed mid-generation, or a server run that died), and
//        generates them. Callers choose nothing: only due rows are processed,
//        so calling it early merely runs due work sooner.
//
// The plan logic lives in plan.ts, a port of the app's StarterPlanRepository.

import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient, type SupabaseClient } from "jsr:@supabase/supabase-js@2";
import {
  type AiCall,
  asMap,
  type ChatMessage,
  dateKey,
  generatePlan,
  intValue,
  type Json,
  openAiRequestBody,
  profileFromPrivateRow,
  text,
  type WeightUnit,
  weightUnitFrom,
} from "./plan.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const OPENAI_KEY = Deno.env.get("OPENAI_API_KEY");
const GEMINI_KEY = Deno.env.get("GEMINI_API_KEY");

// The OpenAI model is read from ai_model_settings (feature starter_plan) on
// every run, like the app does, so a change there applies at once.
const DEFAULT_OPENAI_MODEL = "gpt-6-luna";
const GEMINI_MODEL = "gemini-3.5-flash-lite";

// A run must finish inside the Edge Function wall-clock limit (400 s on the
// Pro plan). A run that dies anyway is reclaimed after STALE_SECONDS, which
// must stay above the budget; the cron filter in the migration matches it.
const RUN_BUDGET_MS = 360_000;
const OPENAI_TIMEOUT_MS = 150_000;
const STALE_SECONDS = 420;
const MAX_ATTEMPTS = 3;
const CRON_BATCH_SIZE = 3;

const CORS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(status: number, value: unknown): Response {
  return new Response(JSON.stringify(value), {
    status,
    headers: { ...CORS, "content-type": "application/json" },
  });
}

type StarterPlanRow = {
  user_id: string;
  status: string;
  attempts: number;
  period_start: string | null;
  updated_at: string;
  weight_unit: string | null;
};

// ------------------------------------------------------------ AI providers

class Deadline {
  private readonly endsAt = Date.now() + RUN_BUDGET_MS;

  timeout(capMs: number): number {
    const remaining = this.endsAt - Date.now() - 1_000;
    if (remaining < 5_000) {
      throw new Error("Starter-plan run budget exhausted.");
    }
    return Math.min(capMs, remaining);
  }
}

async function postJson(
  url: string,
  headers: Record<string, string>,
  body: unknown,
  timeoutMs: number,
): Promise<Json> {
  const response = await fetch(url, {
    method: "POST",
    headers: { "content-type": "application/json", ...headers },
    body: JSON.stringify(body),
    signal: AbortSignal.timeout(timeoutMs),
  });
  const payload = await response.text();
  if (!response.ok) {
    throw new Error(`HTTP ${response.status}: ${payload.slice(0, 300)}`);
  }
  return asMap(JSON.parse(payload));
}

async function starterPlanModel(db: SupabaseClient): Promise<string> {
  try {
    const { data } = await db
      .from("ai_model_settings")
      .select("model")
      .eq("feature", "starter_plan")
      .maybeSingle();
    const model = text(data?.model);
    if (model !== "") return model;
  } catch (error) {
    console.error(`AI model setting unavailable: ${error}`);
  }
  return DEFAULT_OPENAI_MODEL;
}

async function openAiChat(
  model: string,
  messages: ChatMessage[],
  maxTokens: number,
  temperature: number,
  deadline: Deadline,
): Promise<string> {
  if (!OPENAI_KEY) throw new Error("OPENAI_API_KEY not configured");
  const result = await postJson(
    "https://api.openai.com/v1/chat/completions",
    { Authorization: `Bearer ${OPENAI_KEY}` },
    openAiRequestBody(model, messages, maxTokens, temperature),
    deadline.timeout(OPENAI_TIMEOUT_MS),
  );
  const choices = Array.isArray(result["choices"]) ? result["choices"] : [];
  const content = text(asMap(asMap(choices[0])["message"])["content"]);
  if (content === "") {
    throw new Error("OpenAI returned an empty starter-plan response.");
  }
  return content;
}

async function geminiChat(
  messages: ChatMessage[],
  maxTokens: number,
  temperature: number,
  deadline: Deadline,
): Promise<string> {
  if (!GEMINI_KEY) throw new Error("GEMINI_API_KEY not configured");
  const system = messages
    .filter((m) => m.role === "system" && m.content !== "")
    .map((m) => m.content)
    .join("\n\n");
  const contents = messages
    .filter((m) => m.role !== "system")
    .map((m) => ({
      role: m.role === "assistant" ? "model" : "user",
      parts: [{ text: m.content }],
    }));
  const result = await postJson(
    `https://generativelanguage.googleapis.com/v1beta/models/${GEMINI_MODEL}:generateContent`,
    { "x-goog-api-key": GEMINI_KEY },
    {
      ...(system ? { system_instruction: { parts: [{ text: system }] } } : {}),
      contents,
      generationConfig: {
        maxOutputTokens: maxTokens,
        temperature,
        responseMimeType: "application/json",
      },
    },
    deadline.timeout(RUN_BUDGET_MS),
  );
  const candidates = Array.isArray(result["candidates"])
    ? result["candidates"]
    : [];
  const parts = asMap(asMap(candidates[0])["content"])["parts"];
  const content = Array.isArray(parts) ? text(asMap(parts[0])["text"]) : "";
  if (content === "") {
    throw new Error("Gemini returned an empty starter-plan response.");
  }
  return content;
}

function providers(
  model: string,
  deadline: Deadline,
): { primary: AiCall; repair: AiCall } {
  const primary: AiCall = async (messages, { maxTokens, temperature }) => {
    try {
      return await openAiChat(model, messages, maxTokens, temperature, deadline);
    } catch (openAiError) {
      try {
        return await geminiChat(messages, maxTokens, temperature, deadline);
      } catch (geminiError) {
        throw new Error(
          `Starter-plan AI providers failed. OpenAI: ${openAiError}; Gemini: ${geminiError}`,
        );
      }
    }
  };
  const repair: AiCall = (messages, { maxTokens, temperature }) =>
    geminiChat(messages, maxTokens, temperature, deadline);
  return { primary, repair };
}

// ------------------------------------------------------------ plan runs

function todayUtc(): Date {
  return new Date(dateKey(new Date()) + "T00:00:00Z");
}

/** Keeps the requested start date unless it is missing or already stale
 * (an old stuck request), in which case the plan starts today. */
function planPeriod(periodStart: string | null): { start: Date; end: Date } {
  const today = todayUtc();
  const requested = periodStart
    ? new Date(periodStart.slice(0, 10) + "T00:00:00Z")
    : null;
  const oldest = new Date(today.getTime() - 3 * 86_400_000);
  const start = requested && !Number.isNaN(requested.getTime()) &&
      requested >= oldest
    ? requested
    : today;
  return { start, end: new Date(start.getTime() + 27 * 86_400_000) };
}

/** The unit sent with the request; for requests from apps before 3.0.33 the
 * unit chosen at signup (account metadata); otherwise lb, the app default. */
async function weightUnitFor(
  db: SupabaseClient,
  row: StarterPlanRow,
): Promise<WeightUnit> {
  const requested = weightUnitFrom(row.weight_unit);
  if (requested) return requested;
  try {
    const { data } = await db.auth.admin.getUserById(row.user_id);
    const signup = weightUnitFrom(
      data?.user?.user_metadata?.["signup_workout_weight_unit"],
    );
    if (signup) return signup;
  } catch (error) {
    console.error(`starter-plan ${row.user_id}: unit lookup failed: ${error}`);
  }
  return "lb";
}

async function runPlan(db: SupabaseClient, row: StarterPlanRow): Promise<void> {
  try {
    const { data: privateRow, error: profileError } = await db
      .from("profile_private")
      .select("*")
      .eq("id", row.user_id)
      .maybeSingle();
    if (profileError) throw new Error(profileError.message);
    if (!privateRow) throw new Error("No private profile for this user.");

    const profile = profileFromPrivateRow(
      privateRow as Json,
      await weightUnitFor(db, row),
    );
    const { primary, repair } = providers(
      await starterPlanModel(db),
      new Deadline(),
    );
    const plan = await generatePlan(profile, primary, repair);
    const { start, end } = planPeriod(row.period_start);

    // Only the run holding the current claim may publish its result.
    const { data: published, error: publishError } = await db
      .from("starter_plans")
      .update({
        status: "ready",
        plan: plan.normalized,
        raw_workout: plan.rawWorkout,
        raw_meal: plan.rawMeal,
        last_error: "",
        period_start: dateKey(start),
        period_end: dateKey(end),
        generated_at: new Date().toISOString(),
        generated_by: "server",
      })
      .eq("user_id", row.user_id)
      .eq("status", "generating")
      .eq("attempts", row.attempts)
      .select("user_id");
    if (publishError) throw new Error(publishError.message);
    if (!published || published.length === 0) {
      console.log(`starter-plan ${row.user_id}: claim lost, result dropped`);
      return;
    }

    const goals = asMap(plan.normalized["nutrition_goals"]);
    const calories = String(intValue(goals["calories"]));
    const { error: macrosError } = await db
      .from("profile_private")
      .update({
        workout_plan: plan.rawWorkout,
        meal_plan: plan.rawMeal,
        caloric_intake_per_day: calories,
        calories_intake: calories,
        protein_per_day: String(intValue(goals["protein_g"])),
        carbs_per_day: String(intValue(goals["carbs_g"])),
        fats_per_day: String(intValue(goals["fat_g"])),
      })
      .eq("id", row.user_id);
    if (macrosError) {
      console.error(
        `starter-plan ${row.user_id}: macros not saved: ${macrosError.message}`,
      );
    }
    console.log(`starter-plan ${row.user_id}: ready (attempt ${row.attempts})`);
  } catch (error) {
    const message = String(error instanceof Error ? error.message : error)
      .slice(0, 1000);
    const finalAttempt = row.attempts >= MAX_ATTEMPTS;
    console.error(
      `starter-plan ${row.user_id}: attempt ${row.attempts} failed: ${message}`,
    );
    // Earlier attempts go back to the queue for the next cron tick.
    const { error: updateError } = await db
      .from("starter_plans")
      .update({
        status: finalAttempt ? "failed" : "requested",
        last_error: message,
      })
      .eq("user_id", row.user_id)
      .eq("status", "generating")
      .eq("attempts", row.attempts);
    if (updateError) {
      console.error(
        `starter-plan ${row.user_id}: failure not recorded: ${updateError.message}`,
      );
    }
  }
}

async function claim(
  db: SupabaseClient,
  userId: string | null,
): Promise<StarterPlanRow[]> {
  const { data, error } = await db.rpc("claim_starter_plans", {
    p_user_id: userId,
    p_batch_size: userId ? 1 : CRON_BATCH_SIZE,
    p_stale_seconds: STALE_SECONDS,
    p_max_attempts: MAX_ATTEMPTS,
  });
  if (error) throw new Error(`claim failed: ${error.message}`);
  return (data ?? []) as StarterPlanRow[];
}

function runInBackground(db: SupabaseClient, rows: StarterPlanRow[]): void {
  if (rows.length === 0) return;
  const work = Promise.all(rows.map((row) => runPlan(db, row)));
  // Keeps the worker alive after the 202 response until the plans are saved.
  const runtime = (globalThis as {
    EdgeRuntime?: { waitUntil(promise: Promise<unknown>): void };
  }).EdgeRuntime;
  runtime?.waitUntil(work);
}

// ------------------------------------------------------------ requests

async function handleUserRequest(
  db: SupabaseClient,
  req: Request,
  body: Json,
): Promise<Response> {
  const token = (req.headers.get("authorization") ?? "")
    .replace(/^Bearer\s+/i, "");
  if (!token) return json(401, { error: "authentication required" });
  const { data: auth, error: authError } = await db.auth.getUser(token);
  if (authError || !auth?.user) {
    return json(401, { error: "authentication required" });
  }
  const userId = auth.user.id;
  const force = body["force"] === true;

  const { data: existing, error: loadError } = await db
    .from("starter_plans")
    .select("status, updated_at, period_start")
    .eq("user_id", userId)
    .maybeSingle();
  if (loadError) return json(500, { error: loadError.message });

  if (existing?.status === "ready" && !force) {
    return json(200, { status: "ready" });
  }
  const freshGeneration = existing?.status === "generating" &&
    Date.now() - new Date(existing.updated_at).getTime() <
      STALE_SECONDS * 1000;
  if (freshGeneration && !force) {
    return json(202, { status: "generating" });
  }

  const weightUnit = weightUnitFrom(body["weight_unit"]);
  const startText = text(body["start_date"]);
  const { start, end } = planPeriod(
    /^\d{4}-\d{2}-\d{2}$/.test(startText) ? startText : null,
  );
  const { error: queueError } = await db.from("starter_plans").upsert({
    user_id: userId,
    status: "requested",
    attempts: 0,
    prompt_version: 2,
    ...(weightUnit ? { weight_unit: weightUnit } : {}),
    period_start: dateKey(start),
    period_end: dateKey(end),
    last_error: "",
    requested_at: new Date().toISOString(),
  }, { onConflict: "user_id" });
  if (queueError) return json(500, { error: queueError.message });

  runInBackground(db, await claim(db, userId));
  return json(202, { status: "generating" });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  if (req.method !== "POST") return json(405, { error: "POST only" });

  const db = createClient(SUPABASE_URL, SERVICE_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  let body: Json = {};
  try {
    body = asMap(await req.json());
  } catch {
    body = {};
  }

  try {
    if (body["source"] === "cron") {
      const rows = await claim(db, null);
      runInBackground(db, rows);
      return json(202, { claimed: rows.length });
    }
    return await handleUserRequest(db, req, body);
  } catch (error) {
    console.error(`starter-plan request failed: ${error}`);
    return json(500, { error: "starter plan request failed" });
  }
});

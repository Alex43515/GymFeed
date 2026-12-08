const MAX_RETRIES = 2;
const RETRY_WINDOW_MS = 8_000;
const MAX_WAITING_REQUESTS = 16;
let retrySlotsInUse = 0;

const temporaryRateCodes = new Set([
  "rate_limit_exceeded",
  "rate_limit_error",
  "slow_down",
]);

const hardQuotaCodes = new Set([
  "insufficient_quota",
  "billing_hard_limit_reached",
  "organization_usage_limit_exceeded",
  "organization_spend_limit_exceeded",
  "project_spend_limit_exceeded",
  "api_key_spend_limit_exceeded",
  "credit_balance_exhausted",
]);

function retryAfterMs(headers: Headers): number | undefined {
  const value = headers.get("retry-after")?.trim();
  if (!value) return undefined;
  if (/^\d+$/.test(value)) return Number(value) * 1_000;
  const until = Date.parse(value);
  return Number.isNaN(until) ? undefined : Math.max(0, until - Date.now());
}

async function shouldRetry(response: Response, retryAfter: number | undefined) {
  if (response.status !== 429 && response.status !== 503) return false;
  if (response.headers.get("x-should-retry") === "false") return false;

  const contentType = response.headers.get("content-type");
  const payload = contentType?.includes("json")
    ? await response.clone().json().catch(() => null)
    : null;
  const code = payload?.error?.code;
  const type = payload?.error?.type;
  if (hardQuotaCodes.has(code) || hardQuotaCodes.has(type)) return false;
  if (response.status === 503) return true;

  if (temporaryRateCodes.has(code ?? type)) return true;
  // A bare 429 is ambiguous. Retry when the provider gives an explicit wait.
  return code == null && type == null && retryAfter !== undefined;
}

function waitForRetry(ms: number, signal: AbortSignal) {
  signal.throwIfAborted();
  return new Promise<void>((resolve, reject) => {
    const onAbort = () => {
      clearTimeout(timer);
      reject(signal.reason);
    };
    const timer = setTimeout(() => {
      signal.removeEventListener("abort", onAbort);
      resolve();
    }, ms);
    signal.addEventListener("abort", onAbort, { once: true });
  });
}

/** Replay only rejected inference calls. Never replay a successful stream. */
export async function fetchInferenceWithRetry(
  send: () => Promise<Response>,
  signal: AbortSignal,
): Promise<Response> {
  const retryUntil = performance.now() + RETRY_WINDOW_MS;
  let hasRetrySlot = false;
  let response: Response | undefined;
  try {
    signal.throwIfAborted();
    response = await send();

    for (let retry = 0; retry < MAX_RETRIES; retry++) {
      const retryAfter = retryAfterMs(response.headers);
      const backoff = Math.max(retryAfter ?? 0, 400 * 2 ** retry);
      const delay = backoff + Math.random() * 200;
      if (performance.now() + delay >= retryUntil) return response;
      if (!hasRetrySlot && retrySlotsInUse >= MAX_WAITING_REQUESTS) {
        return response;
      }
      if (!await shouldRetry(response, retryAfter)) return response;
      signal.throwIfAborted();
      if (performance.now() + delay >= retryUntil) return response;

      if (!hasRetrySlot) {
        // The error-body read above can yield to other requests on this worker.
        if (retrySlotsInUse >= MAX_WAITING_REQUESTS) return response;
        retrySlotsInUse++;
        hasRetrySlot = true;
      }

      await waitForRetry(delay, signal);
      if (performance.now() >= retryUntil) return response;
      signal.throwIfAborted();
      void response.body?.cancel().catch(() => {});
      response = await send();
    }

    return response;
  } catch (error) {
    void response?.body?.cancel().catch(() => {});
    throw error;
  } finally {
    if (hasRetrySlot) retrySlotsInUse--;
  }
}

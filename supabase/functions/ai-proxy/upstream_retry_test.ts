import assert from "node:assert/strict";
import { fetchInferenceWithRetry } from "./upstream_retry.ts";

function upstreamError(status: number, code: string, retryAfter?: string) {
  return Response.json({ error: { code } }, {
    status,
    headers: retryAfter ? { "Retry-After": retryAfter } : undefined,
  });
}

Deno.test("retries a rate limit and an overload before returning the original success stream", async () => {
  const success = new Response("data: result\n\n", {
    headers: { "content-type": "text/event-stream" },
  });
  const responses = [
    upstreamError(429, "slow_down", "1"),
    upstreamError(503, "server_is_overloaded"),
    success,
  ];
  const sentAt: number[] = [];
  const response = await fetchInferenceWithRetry(() => {
    sentAt.push(performance.now());
    return Promise.resolve(responses.shift()!);
  }, new AbortController().signal);

  assert.equal(responses.length, 0);
  assert.ok(sentAt[1] - sentAt[0] >= 995);
  assert.ok(sentAt[2] - sentAt[1] >= 795);
  assert.equal(response, success);
  assert.equal(await response.text(), "data: result\n\n");
});

Deno.test("billing, unknown 429, ordinary errors and long server delays are returned as received", async () => {
  const failures = [
    upstreamError(429, "insufficient_quota", "1"),
    upstreamError(429, "credit_balance_exhausted"),
    upstreamError(429, "api_key_spend_limit_exceeded", "1"),
    upstreamError(429, "organization_usage_limit_exceeded", "1"),
    upstreamError(429, "project_spend_limit_exceeded", "1"),
    upstreamError(429, "unknown"),
    upstreamError(400, "invalid_request"),
    upstreamError(429, "rate_limit_exceeded", "60"),
    upstreamError(
      503,
      "server_is_overloaded",
      new Date(Date.now() + 60_000).toUTCString(),
    ),
  ];
  for (const failure of failures) {
    const expectedBody = await failure.clone().text();
    let calls = 0;
    const response = await fetchInferenceWithRetry(() => {
      calls++;
      return Promise.resolve(failure);
    }, new AbortController().signal);
    assert.equal(calls, 1);
    assert.equal(response, failure);
    assert.equal(await response.text(), expectedBody);
  }
});

Deno.test("continuous overload sends at most three attempts", async () => {
  let calls = 0;
  const response = await fetchInferenceWithRetry(() => {
    calls++;
    return Promise.resolve(upstreamError(503, "server_is_overloaded"));
  }, new AbortController().signal);
  assert.equal(calls, 3);
  assert.equal(response.status, 503);
  await response.text();
});

Deno.test("a busy worker limits the number of requests it holds for retry", async () => {
  const outcomes = await Promise.all(Array.from({ length: 40 }, async () => {
    let attempts = 0;
    const response = await fetchInferenceWithRetry(() => {
      attempts++;
      return Promise.resolve(
        attempts === 1
          ? new Response("busy", {
            status: 503,
          })
          : new Response("ok"),
      );
    }, new AbortController().signal);
    await response.text();
    return { attempts, status: response.status };
  }));
  assert.equal(outcomes.filter((outcome) => outcome.status === 200).length, 16);
  assert.equal(outcomes.filter((outcome) => outcome.attempts === 1).length, 24);
});

Deno.test("a cancelled wait does not retry and frees its slot", async () => {
  const controller = new AbortController();
  let calls = 0;
  const response = fetchInferenceWithRetry(() => {
    calls++;
    return Promise.resolve(new Response("busy", { status: 503 }));
  }, controller.signal);
  setTimeout(() => controller.abort(), 10);
  await assert.rejects(response, { name: "AbortError" });
  assert.equal(calls, 1);
});

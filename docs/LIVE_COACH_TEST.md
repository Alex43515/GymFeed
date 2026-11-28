# Android Live Coach internal test

Branch: `codex/live-coach`. Pushes automatically publish Android Internal testing;
the workflow forces this branch to Internal testing even on a manual dispatch.
No iOS workflow is triggered by this branch.

Open **Train → routine → Start workout → Live Coach · Test** under an exercise.
Grant explicit session sharing consent and camera permission. Use a stable phone
support and an easy practice set with your entire body in frame and no bystanders.

CameraX keeps the latest 640×480 RGBA frame; MediaPipe Pose Landmarker Lite runs
on-device up to 10 Hz on its own executor. The overlay shows landmarks. A bounded
eight-second memory buffer retains sampled landmarks at about 4 Hz and clear JPEGs
at most every 750 ms. Up to four unmirrored JPEGs and the time series go to the existing authenticated AI proxy,
using `ai_model_settings.live_coach` (Luna default). No Supabase media upload or
session-history write occurs. Native offline Android TTS reads one short cue.

The additive model-setting migration is included with the branch. Until that
migration is applied, Live Coach inherits the existing `ai_coach` database
assignment (verified as Luna), so the internal build needs no production schema
change. An eventual dedicated `live_coach` row takes precedence.

Checks occur at most every ten seconds, one at a time, only with a full-body
sequence and at least two images. Each check claims **one shared daily AI interaction**;
failed AI calls refund it. Unlike other AI tools, continuous mode fails closed
if the usage server cannot count the call. Sessions pause after five minutes.
Image selection keeps temporal endpoints and adds distinct centered/scaled body
postures, retaining a sampled, trackable squat bottom even if the endpoints are
standing. JPEG quality is 85 and images use high detail. This is evidence selection,
not an on-device diagnosis.
Low-confidence output never becomes a technique correction. The structured reply
includes a validated reason: no specific correction, uncertain/incomplete movement,
or a concrete image problem. A visible movement without a supported correction
does not produce a camera-visibility warning. Local tracking names unreliable or
cropped joints instead of always saying to move back. The latest AI result stays
on screen after the temporary cue expires; it is not persisted remotely.
This is periodic guidance with network latency,
not a realtime safety system, injury assessment, or replacement for a trainer.

Pause, backgrounding, leaving, a camera switch, or losing body visibility invalidates
pending advice. There is no automatic background resume or queued speech. Requests
already sent cannot be recalled. Provider retention rules still apply.

The screen stays on while camera setup/tracking/AI checks are active, and returns
to normal sleep behavior on pause, failure, backgrounding or exit. A brief (<1.5s)
joint occlusion does not erase good samples. Missing/multiple people invalidate
immediately, and only clear frames are eligible for AI snapshots.

The voice panel reports loading, readiness, media mute and playback errors. An
offline US-English voice is preferred, with any installed offline English voice
as fallback. Network/uninstalled voices are excluded. A startup greeting and
Test voice need no AI request. Voice settings opens Android TTS settings. AI
requests/replies and gathering progress are visible, and a stalled access check
pauses instead of waiting silently. The OpenAI response schema is passed as the
raw object schema; AiService adds the provider wrapper exactly once.

## Device acceptance

- Front/back camera, portrait/landscape, overlay alignment and all-body framing.
  Rotating pauses the session; check framing and explicitly resume.
- Permission denial, permanent denial, interruption by another camera app.
- Offline/no English offline TTS voice: readable cue remains available.
- Test voice/startup greeting, English GB fallback, media volume zero, TTS errors.
- Leave the phone untouched beyond its screen timeout while tracking and during
  an AI check: it stays on. Pause/leave: normal sleep timeout is restored.
- One confident cue without overlapping/repeated speech; mute cancels speech.
- Pause/back/home during pending AI request: no late advice, camera indicator off.
- Missing joints, another person, network loss, daily limit: no repeated spending.
- Confirm selected exercise in prompts, existing workout state survives navigation.
- Confirm Android version, thermal/battery behavior and camera on a real device.

Automated session tests cover accounting, sample quality, stale responses,
overlapping requests, pause/resume, confidence, mute, and session duration. Physical
camera/TTS accuracy and exercise-coaching quality still require the device checks.

Every Android upload now also runs `LiveCoachRuntimeInstrumentation` on an Android emulator
against the optimized release variant. It must load the bundled pose model,
process frames, close and reopen successfully before the Play upload is allowed.
This specifically catches R8/JNI/Flogger startup failures missed by Flutter tests.
MediaPipe and Flogger are protected by release keep rules; a Java runtime linkage
failure is reported in the Live Coach screen instead of escaping its worker and
terminating the app. Native signals still require a device crash trace.
The harness uses Android's Instrumentation API directly, avoiding the legacy
AndroidX test runner bundled by Flutter's integration_test plugin. The CI script
requires an explicit completion marker and success result code, and captures
logcat even on failure; an aborted run or zero discovered tests cannot pass.

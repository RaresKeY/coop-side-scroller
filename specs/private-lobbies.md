# Private playtest lobbies

Owners: `src/private_lobby.gd`, browser menus in `src/main.gd`, `server/turn/worker.mjs` (`PrivateLobbies`), `server/turn/lobby.test.mjs`, `tests/browser_relay.py --lobby` and `tests/browser_lobby_cross_network.py`.

## User flow

Enter the private playtest key through the masked browser-native menu dialog once per page load, select a route, and open **Private rooms**. Room names use the same dialog with ordinary single-line text. Enter your player name, then create a named room or click Join on a listed room. Player names are exchanged peer-to-peer after connection, outside the lobby service. The list is available only to key holders. Once a partner joins, both peers automatically obtain fresh temporary TURN credentials (unless direct-only is explicitly selected) and exchange versioned SDP/ICE. No manual invitation/reply copying is required. A displayed eight-hex-character room ID distinguishes names; it is not a password and cannot authorize access by itself.

After an initial transport failure (failed ICE, connect/gather timeout, pre-connection disconnect timeout or no candidates), an unestablished private room offers **Retry with Compatibility (TLS 443)** when the service advertises retry support. Either player can click it. Both clients keep polling; the service advances the room to epoch 1, clears previous signals/readiness, and both peers restart with fresh credentials/session and TLS-only relay configuration. The guest waits for the new host offer. Epoch 1 enforces TLS when each peer begins WebRTC, independently of menu changes; it does not change the selected route for later rooms. A failed TLS attempt returns to setup; this is one explicit retry, not automatic reconnect. Authentication/service failures and ended established games retain their existing teardown. Waiting for a retry keeps the ordinary seat leases and absolute room lifetime. Older deployed services do not advertise support, so clients retain the existing failure flow until the Worker is updated. Manual pairing still requires starting again with fresh codes.

Back / leave room cancels setup and removes the room best-effort. Menu temporarily hides a pending lobby; closing Menu restores it. Solo invalidates pending HTTP results and RTC callbacks. Setup panels suppress gameplay input. List refresh preserves existing buttons/focus when contents are unchanged; long room names clip within a scroll list. Manual pairing remains behind **Manual connection (advanced)** for diagnostics and existing tests. Native ENet and the two-keyboard lab are unchanged.

## Service contract

The existing tagged credential Worker also accepts `POST /v1/lobby` over HTTPS. Every action requires the same Origin allowlist, hash-verified bearer playtest key (8–128 ASCII chars, e.g., `ember-xxxx-xxxx`, held in the Secret Service vault) and server-enforced key expiry as `/v1/ice`. CORS preflight permits POST, Authorization and Content-Type. No key, seat token or SDP is placed in URLs, page storage, source, logs or public listings. Responses are no-store. Public Pages contains only endpoint addresses.

JSON requests have `version:1` and `action:list|create|join|sync|leave`, bounded to 65,536 bytes. `create` uses a trimmed room name (1–32 characters, no ASCII controls) and a client-generated random 128-bit `seat`; retries with the same host seat are idempotent. `join` supplies an eight-uppercase-hex `id` and a new random seat. `sync`/`leave` require the reserved seat. Sync may supply a versioned Base64 `signal`, Boolean `ready`, Boolean `retryTls` and integer `epoch` (0 or 1; omitted means 0); replies include the partner's signal, player count and completion state. Signal bodies reuse the manual envelope's game/version/protocol/role/session/SDP/candidate limits. The total request bound may be reached before the envelope maximum. Offers and answers are immutable within an epoch; mismatched answer sessions, core protocols or adapter envelope versions reject. Clients advertise Boolean `retryCapable:true` on requests. Seat capabilities persist in the room; omitted capability on legacy rooms/clients means unsupported. Create/join replies report `retrySupported` immediately, so failures before the first sync can offer retry. It is true only when the host and any occupied guest seat support retry. Sync also reports this capability and the current `epoch`. Mixed-version retry requests and legacy joins into epoch 1 reject with `retry_unsupported`; clients show reload guidance. A failed setup waiting for retry exits with that guidance if a later poll reports an unsupported partner. A seat-authenticated `retryTls:true` advances epoch 0 to 1 once, idempotently clearing offer, answer and both readiness flags. Sync from a different epoch only renews the caller's lease and returns the current epoch with no signal; stale signals/readiness never enter the new attempt. Duplicate retry requests cannot clear fresh TLS signals. Invalid readiness types reject before any epoch transition, including stale requests. Back/leave and Solo invalidate awaited results and clear local retry state.

One SQLite Durable Object named `private-playtest-v1` serializes reservations with `blockConcurrencyWhile`. It holds at most 32 setup rooms and exactly two seats per room. Each room is stored under its own key, comfortably below SQLite’s 2 MB value cap even with two maximum-size signals; a directory-wide value could exceed that cap. Only changed room records are written. Initial single-value records migrate on access without dropping reserved seats or signals. Full rooms disappear from listings, and simultaneous third joins reject. Seat ownership is separate from the shared tester key: another key holder cannot read a room's signals or delete it merely by knowing its listed ID. A shared key does not provide individual tester identity, bans or trust between invited testers.

Visible directories poll every five seconds; setup peers sync every two seconds, with no overlapping requests per client. Explicit Refresh retries listing errors. A definitive expired-room response immediately clears setup and reopens the directory; other setup failures return to setup after three sync failures. A failed directory refresh clears stale Join buttons. Temporary failures retry on the five-second poll; authentication/rate-limit failures require explicit Refresh. Room-service failures display the HTTP status and an allowlisted machine error code (unrecognized codes show `unknown_error`), retained in the final setup failure message; response bodies, credentials and signaling are never displayed. HTTP has a ten-second timeout, bounded responses and no redirects. The directory's per-location limits are 120 requests/minute/IP and 600/minute/shared key, separate from the existing TURN issuance limits. These are not global budget caps. An open directory can generate approximately 720 requests/hour/viewer; setup normally lasts seconds. Hibernating WebSockets are deferred if usage justifies them.

Rooms have a five-minute lease for each occupied seat and a one-hour absolute setup lifetime. Reads prune expired rooms; a Durable Object alarm also cleans abandoned rooms at the earliest occupied-seat or absolute deadline. Other rooms and diagnostic uploads cannot postpone that alarm. Expiry pruning is persisted even when a subsequent action is rejected. A hidden host still needs to renew its five-minute lease; a closed/suspended tab can expire an unfinished room. The host reserves the room without allocating TURN or gathering ICE, then begins its offer only when a second seat joins. Waiting therefore does not consume one-hour relay credential lifetime. Leaving either seat closes setup; create a fresh room for another attempt. The explicit compatibility retry reuses an unfinished room within its existing lifetime. Once both browsers report connected, the directory deletes the room and its signals. A remaining peer treats an absent room after connection as completed cleanup, not a gameplay failure. Lost responses are safe to retry for list/join/sync/leave/create with the same seat. The UI cancels failed entry attempts; an uncertain create expires by lease.

Active storage deletion is not a promise about Cloudflare's provider-level backups/SQLite recovery retention. Only bounded ephemeral signaling is stored; account keys and TURN credentials never enter the directory. The Worker receives scoped TURN secrets separately for issuance.

Clients remember whether the transport has connected for the current room, sampling during polling and before/after awaited sync responses. Readiness remains true after that first connection, matching the server's sticky readiness. A connection completed while HTTP was in flight survives missing-room cleanup, including after earlier setup errors. A temporary ICE disconnection also preserves this independence from signaling: room errors cannot shorten the transport's ten-second disconnect grace. Transport failed/closed states and that grace deadline still end the session. Leaving or starting a new room clears the remembered establishment.

Connection attempts and room cleanup are recorded as described in [diagnostics](diagnostics.md). Stored reports remain separate from ephemeral signaling.

## Engine and network boundaries

The service carries connection setup only. WebRTC data channels carry gameplay directly where possible, or through TURN when required. The C++ core remains host-authoritative, transport-independent and engine-independent. Every browser has its own Wasm core. No simulation, clocks, rendering, input capture or physics moved to Cloudflare. Signaling availability is unnecessary after connection; TURN may still be needed for the session's traffic.

Host migration, reconnect/ICE restart, individual accounts, public lobby discovery, password-per-room and join-by-link are not implemented. TCP-only operation and broader NAT behavior remain unverified. Host exit ends play. The tester key still needs one private transfer and expires under the existing invitation policy.

## Deployment and verification

Use the existing operator's tagged deployment with `--lobbies`:

```sh
cd ~/workspace/tooling/cloudflare-api
./bin/build
./cloudflare test
./cloudflare worker-deploy coop-side-scroller-issuer --script ember-coop-credentials --source /absolute/path/coop-side-scroller/server/turn/worker.mjs --lobbies
./cloudflare worker-probe coop-side-scroller-issuer
```

The operator adds the `LOBBIES` binding, lobby rate limiters and initial `ember-lobbies-v1` migration using `new_sqlite_classes`. It checks the existing binding type/class and does not repeat namespace creation or remove bindings accidentally. The settings endpoint does not expose the migration tag. No paid plan or unrelated service is changed. Runtime dependencies remain package-free.

```sh
deno test --no-config server/turn/worker.test.mjs server/turn/lobby.test.mjs
# Prepared Web build, actual game and live protected backend:
gamescope --backend headless -W 960 -H 540 -w 960 -h 540 --xwayland-count 1 -- python3 tests/browser_relay.py --lobby
```

Offline tests cover authorization, concurrency, capacity, idempotency, membership isolation, immutable/session-matched signals, cleanup and migration. The 32-room capacity case includes near-maximum offer/answer envelopes. Live two-window and workstation↔Runpod tests exercise the deployed directory, temporary TURN credentials and actual replicated gameplay. Exact results and limits are recorded in [verification](verification.md).

Provider contract references: [SQLite value limits](https://developers.cloudflare.com/durable-objects/platform/limits/), [storage and alarms](https://developers.cloudflare.com/durable-objects/api/sqlite-storage-api/), [migrations](https://developers.cloudflare.com/durable-objects/reference/durable-objects-migrations/) and [pricing](https://developers.cloudflare.com/durable-objects/platform/pricing/). No free-usage or spending-cap guarantee follows from the prototype's request limits; monitor the actual account.

## Separate-network lobby acceptance

The public Pages `8cf749d` lobby flow passed workstation Chromium host ↔ Runpod Chrome guest using native DOM key entry, automatic Create/Join, relay/relay traffic and replicated movement/combat. The signaling record was cleaned up before gameplay verification. The full result, artifact/evidence identity and remaining browser/network gaps are in [verification](verification.md#separate-network-private-lobby).

Run `tests/browser_lobby_cross_network.py` under headless Gamescope only after explicitly preparing the separate controller; [Runpod testing](../design/runpod-agent-browser.md) owns that lifecycle. The harness joins only its captured room ID, supports old/current key fields and waits for Godot to consume directory completion before Create. It does not allocate cloud resources. Inspect `build/lobby-cross-network-latest.json` rather than relying solely on Gamescope's process status.

Directory reads have their own in-flight flag and generation. A Join/Create action can proceed during a slow refresh, retiring the older read's UI callback before membership starts. Closing also retires pending reads. A late directory success/error cannot replace membership state or its status text.

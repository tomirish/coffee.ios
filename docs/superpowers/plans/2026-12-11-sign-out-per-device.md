# Sign Out Per Device Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** The Account screen shows "This iPhone · Sign out", then "Other devices" by name and last
use, each with Sign out, then "Sign out of all other devices"; each person sees and ends only
their own sign-ins.

**Architecture:** Three `SECURITY DEFINER` Postgres functions in the accounts project
(`tomirish-net`), called over PostgREST RPC with the person's own access token, read and delete
`auth.sessions` rows filtered by `auth.uid()`. Device names live in a private table keyed by
session id (foreign key to `auth.sessions`, cascade delete), written by the app at launch and
sign-in. Deleting a session row deletes its refresh tokens (cascade), so the device's next refresh
is refused and it signs itself out; its last access token lives out its hour at the Worker, as
"Sign out everywhere" does today.

**Tech Stack:** Postgres SQL (Supabase, migrations in `coffee.ios` `supabase/`), SwiftUI, Swift
Testing, Python 3 stdlib (dev.tools `coffee_synthetic` collector), Grafana alert YAML.

**Spec:** no design spec of its own. The request is Tom's todo item (`claude.agent/todo.md`,
"Sign out per device", 2026-12-11). It replaces the "Account screen (app)" section of dev.tools
`docs/superpowers/specs/2026-12-06-coffee-sign-in-design.md`, which rejected a device list only
because listing needed an admin key in the app. These definer functions don't need one.

## Why this approach (decided, not left to the builder)

- **SECURITY DEFINER RPC, not an Edge Function with the service role.** The Admin API has no way
  to end a session by id: `admin.signOut` takes the session's own JWT. And PostgREST doesn't
  expose the `auth` schema even to the service role. So an Edge Function would still need SQL
  against `auth.sessions`, and on top of that it adds a service-role secret, a deploy, and a
  cold start. With the RPC no secret leaves Postgres, and the ownership filter is one `where`
  clause in a function the tests call directly.
- **Names in our own table, not in `auth.sessions`.** Auth owns `auth.sessions` (its `tag` and
  `user_agent` columns are Auth's, and its migrations may change them). `user_agent` is
  CFNetwork/Darwin text, not a readable name. Our functions only SELECT and DELETE in `auth`.
- **Delete the session row, not `logout?scope=`.** `scope=others` in supabase-swift sends the
  cached access token without refreshing it and swallows a 401 (`AuthClient.signOut`, 2.55.8),
  so with an expired token "all other devices" would silently do nothing. Both kinds of sign-out
  therefore go through our RPC, which goes through the app's sign-in path: refresh once on 401.
- **Last use = `greatest(refreshed_at at time zone 'UTC', updated_at, created_at)`.**
  `refreshed_at` is `timestamp without time zone` in UTC and moves on each token refresh, about
  hourly while the app is in use. So the app shows last use by the day ("Today", "Yesterday",
  "Dec 6"), never "now".

## Global Constraints

- Branch `plan-device-signout`, cut from `leaving` (the newest `Account.swift`/`AccountView.swift`:
  `beforeSignOut` and the Leaving section). Rebase on main once `live-activity`/`leaving` merge.
- Public repo: SQL and Swift carry no user ids, emails or session ids. Tests use made-up UUIDs.
- Function names (PostgREST paths `/rest/v1/rpc/<name>`): `my_sessions`, `name_my_session`,
  `end_my_session`, `end_my_other_sessions`. They're not called "devices", because the keeper
  already has `/api/v1/devices` (push tokens).
- Every function: `security definer`, `set search_path = ''`, fully qualified names,
  `revoke execute ... from public, anon`, `grant execute ... to authenticated`. Supabase's default
  privileges grant `anon` explicitly, so revoking from `public` alone isn't enough.
- A caller's session must still exist, belong to `auth.uid()`, and not be past `not_after`.
  Otherwise the function raises `insufficient_privilege` (42501), which PostgREST answers as 403
  to a signed-in caller and 401 to anon.
- Device name: 1 to 64 characters, no control or bidi-override characters
  (`^[^[:cntrl:]‎‏‪-‮⁦-⁩]{1,64}$`), checked in the table and in
  `name_my_session` (invalid → `invalid_parameter_value`, 22023, PostgREST 400).
- Copy, exact: section rows "This iPhone" + button "Sign out"; header "Other devices"; a row is the
  device name over "Last used Today" / "Last used Yesterday" / "Last used Dec 6"; an unnamed
  session is "Unknown device"; empty: "No other devices"; failure: "Couldn't load your devices";
  button "Sign out of all other devices"; footer "A device you sign out stops working within the
  hour." Confirmation dialogs: "Sign out <name>?" and "Sign out of all other devices?", each with
  a destructive "Sign out".
- Device name the app sends: the model name from a fixed map, `["iPhone19,4": "iPhone Duo"]`, any
  other model `"iPhone"`, simulator `"iPhone Simulator"` (Question 1 decides this).
- Monitoring ships with it (Task 2). Rollout: Tom's TestFlight `beta` group only (Task 7). Julie's
  build waits for Tom's OK.

## Review Focus

1. **"Sign out of all other devices" with an expired access token** (the app has sat in the
   background for over an hour): the RPC gets 401, the app refreshes once and retries, and the
   other devices end. It must never be a silent no-op. Test in Task 3
   (`endOthersRefreshesOnARejectedToken`).
2. **The device was already gone** (it signed itself out, or the other phone ended it) between
   loading the list and tapping Sign out: `end_my_session` succeeds and does nothing, and the list
   reloads without the device. Test in Task 1 (ending twice is a no-op) and Task 5 (every action
   reloads).
3. **An ended device still holding its last access token** (up to an hour): it can't list, name or
   end anything (42501), and its next refresh signs it out. Test in Task 1 (dead session refused).
4. **Sessions from before this build have no name**: they show as "Unknown device" with their
   last use, and can still be ended. Test in Task 1 (`name` null) and Task 5 (label).
5. **A name with control or bidi characters, or over 64 characters,** from a modified client:
   refused by the function and the table check. It's only ever shown back to the same person, and
   SwiftUI shows it as `Text(verbatim:)`. Test in Task 1.

## Security review

| Risk | What stops it |
|---|---|
| Listing or ending another person's sessions (IDOR on `end_my_session(id)`) | Every query filters `user_id = auth.uid()` inside the definer function. A foreign id deletes 0 rows and returns the same empty success, so it isn't an oracle for whether a session id exists. Session ids are random UUIDs and never shown in the UI. SQL test with two users. |
| Anonymous callers | `execute` revoked from `public` and `anon`. The functions also raise when `auth.uid()` is null. Monitored by the synthetic's new door (Task 2). |
| Definer functions widening access | `search_path = ''`; they only SELECT `auth.sessions` and DELETE rows the caller owns; there's no dynamic SQL. The names table is in schema `private`, not exposed by PostgREST, with all privileges revoked from `anon` and `authenticated` and RLS enabled with no policies, so the definer functions are the only way in. |
| Device name is user-supplied text | 64-character limit, control and bidi characters refused in the function and a table `check`. Each person only ever sees their own names. `Text(verbatim:)`, so it's never read as markdown. |
| Stolen access token (≤1 hour, no refresh token) | It can list the victim's devices (names, last-use days), rename its own session, and end the victim's other sessions. Today it can already end every session with `logout?scope=global`, so the only new thing exposed is the names and days. It can't extend itself: it has no refresh token, and once its session is ended the functions refuse it (42501). The Worker accepts it at the keeper until it expires, as today. |
| Stolen refresh token / lost phone | The owner ends that one device from another phone. The cascade deletes its refresh tokens, its next refresh is refused, and it signs itself out. Its last access token works at the Worker for up to an hour (same as today; the footer says so). |
| Least privilege | No new secret anywhere. The app keeps only the publishable key and the person's own token. The migration runs once through the Supabase connector. |
| Supabase advisors | They'll flag the three definer functions as executable by `authenticated` (lint `authenticated_security_definer_function_executable`). That's the design. Record the accepted warnings in the worker README's Supabase section, and treat any other advisor finding as a failure. |

Compared with today, security holds and the lost-phone case gets better: one phone can be ended
without signing out every device the person has.

## Not in this plan

- A phone that's signed out remotely keeps its keeper push registration (`PushTokens.forget` needs
  a working sign-in), so it can still get pot Live Activity pushes. This already happens with
  "Sign out everywhere". File it in `claude.agent/todo.md` (### Coffee) in Task 7, and don't fix
  it here.
- Seeing or ending the other person's devices (Duet's original design). Tom's item says own only.

---

### Task 1: The accounts project's session functions

**Files:**
- Create: `supabase/migrations/20261211000000_own_sessions.sql`
- Create: `supabase/tests/own_sessions_test.sql`

**Interfaces:**
- Produces (PostgREST, `POST /rest/v1/rpc/<name>`, JSON body):
  - `my_sessions()` → `[{id uuid, name text|null, last_used bigint (Unix s), this_device bool}]`,
    sessions not past `not_after`, newest `last_used` first.
  - `name_my_session(name text)` → void (upsert for the caller's session).
  - `end_my_session(id uuid)` → void (deletes `id` if the caller owns it and it isn't the caller's
    own session).
  - `end_my_other_sessions()` → void.
- Internal: `private.session_names(session_id uuid primary key references auth.sessions(id) on
  delete cascade, user_id uuid not null, name text not null check (...))`;
  `private.caller_session() returns uuid` (validates as in Global Constraints, from
  `auth.jwt() ->> 'session_id'`), with execute revoked from `public, anon, authenticated`.

- [ ] **Step 1: Check the live schema, read-only.** Using the Supabase connector's `execute_sql` on
  `tomirish-net`, check: `auth.sessions` has `id, user_id, created_at, updated_at, refreshed_at,
  not_after` and `refreshed_at` is `timestamp without time zone`;
  `has_table_privilege('postgres','auth.sessions','SELECT,DELETE,INSERT,REFERENCES')` and `has_table_privilege('postgres','auth.users','INSERT')` are true (the tests insert made-up rows);
  `auth.refresh_tokens.session_id` cascades on delete. If any of these differs, stop and bring it
  back. Don't adapt the design on the fly.
- [ ] **Step 2: Write `own_sessions_test.sql`.** One `begin; ... rollback;` script that, as
  `postgres`, inserts two made-up users (A, B) into `auth.users` and sessions A1, A2, A3 (A3 with
  `not_after` in the past) and B1 into `auth.sessions`, then impersonates with `set local role
  authenticated` and `set_config('request.jwt.claims', '{"sub":A,"session_id":A1,"role":"authenticated"}', true)`.
  It asserts in `do` blocks that raise on failure:
  `my_sessions()` returns A1 and A2 only, A1 with `this_device`; `name_my_session('iPhone Duo')`
  then lists that name, and a second call renames rather than duplicates; names of 65 characters,
  `''`, `E'a\nb'` and `E'a‮b'` raise 22023; `end_my_session(B1)` leaves B1 in place;
  `end_my_session(A1)` leaves A1; `end_my_session(A2)` deletes A2 and its `session_names` row;
  calling it again succeeds; `end_my_other_sessions()` as A leaves only A1 and leaves B1;
  with claims for a `session_id` that doesn't exist, every function raises 42501;
  with role `anon`, `my_sessions()` raises `insufficient_privilege`. Last line prints `ok`.
- [ ] **Step 3: Write the migration** to the interfaces and Global Constraints above (schema
  `private`, table, RLS on with no policies, revokes, four functions, grants).
- [ ] **Step 4: Apply and test.** Run `apply_migration` with name `own_sessions` and the file's
  exact text. Then send the test file's exact text through `execute_sql`. Expected: `ok`, and
  afterwards `select count(*) from private.session_names` is 0 and no made-up user remains (the
  rollback held). Run `get_advisors` (security): only the three accepted definer-function warnings.
- [ ] **Step 5: Commit.** `git commit -m "Accounts: list and end your own sign-ins" -- supabase/`

### Task 2: Monitoring: the sessions door refuses strangers (dev.tools)

**Files:**
- Modify: `dev.tools/apps/observability/collectors/coffee_synthetic.py` (docstring "the doors",
  a `SESSIONS_URL = f"{SUPABASE_URL}/rest/v1/rpc/my_sessions"`, door `"sessions"` in `check`/`render`/`main`)
- Test: `dev.tools/apps/observability/collectors/tests/test_coffee_synthetic.py`
- Modify: `dev.tools/apps/observability/rules/network.yaml` (`coffee-gate-open` notes: what
  `sessions` is and where to look: the migration, `get_advisors`)

**Interfaces:**
- Consumes: Task 1's `my_sessions` grant (anon has no execute).
- Produces: `coffee_synthetic_gate_closed{door="sessions"}`, 1 only when an unsigned
  `POST {}` (publishable key, no `Authorization`) gets 401. The existing `coffee-gate-open` alert
  covers it with no rule change beyond the notes.

- [ ] **Step 1: Failing tests:** `test_the_sessions_door_is_shut_only_by_a_401` (401 → True; 200
  `[]`, 403, 404 → False) and `test_a_sessions_door_that_does_not_answer_publishes_nothing`.
  Extend `test_everything_as_designed` to include `sessions`.
- [ ] **Step 2: Run** `/opt/homebrew/bin/pytest apps/observability/collectors/tests/test_coffee_synthetic.py -v`: the new tests fail.
- [ ] **Step 3: Implement.** Read `apps/observability/spec.md` first (the collector's header asks
  for it). `fetch(SESSIONS_URL, data=b"{}")` already sends the publishable key.
- [ ] **Step 4: Run the tests:** they pass. Run `/opt/homebrew/bin/ruff check` on the collector: it's clean.
- [ ] **Step 5: Measure, then commit and deploy.** First record the live unsigned answer with one
  `curl -s -o /dev/null -w '%{http_code}' -X POST -H 'apikey: <publishable>' -H 'Content-Type: application/json' -d '{}' https://whjtqpfesffwyrxvupbo.supabase.co/rest/v1/rpc/my_sessions`
  (expected `401`). Then commit to dev.tools main with an explicit pathspec, push, `deploy nas`,
  and after the next hourly run check that `coffee_synthetic_gate_closed{door="sessions"}` reads 1.

### Task 3: One signed-request path, and the sessions API (coffee.ios)

**Files:**
- Modify: `Coffee/API.swift` (move `signed(_:)` and `ask` out of `CoffeeAPI` into `SignedRequests`)
- Create: `Coffee/Sessions.swift`
- Modify: `Coffee/Account.swift` (`Accounts.rest`)
- Test: `CoffeeTests/SessionsTests.swift`

**Interfaces:**
- Produces:
  - `struct SignedRequests: Sendable { var urlSession: URLSession; var tokens: (any TokenSource)?; func data(for: URLRequest) async throws -> (Data, URLResponse) }`.
    Its behaviour is exactly today's `CoffeeAPI.signed`, and `CoffeeAPI` uses it. The existing
    `SigningIn` tests pass unchanged.
  - `Accounts.rest = URL(string: "https://whjtqpfesffwyrxvupbo.supabase.co/rest/v1/")!`
  - `struct SignedInDevice: Decodable, Identifiable, Equatable, Sendable { let id: UUID; let name: String?; let lastUsed: Date; let thisDevice: Bool }`
    (`lastUsed` decoded from Unix seconds)
  - `struct SessionsAPI: Sendable { @MainActor static let live; var base: URL; var urlSession: URLSession = .shared; var tokens: any TokenSource;`
    `func list() async throws -> [SignedInDevice]; func name(_ name: String) async throws; func end(_ id: UUID) async throws; func endOthers() async throws }`.
    Each is `POST base/rpc/<fn>` with `apikey: Accounts.key`, `Content-Type: application/json`,
    and body `{}`, `{"name": …}` or `{"id": …}`. A non-2xx answer throws
    `APIError(message: "The accounts answered <code>", status: code)`.

- [ ] **Step 1: Failing tests** (Stub, FakeTokens from `AccountTests.swift`):
  `listDecodesTheDevices` (a body `[{"id":"…","name":null,"last_used":1765400000,"this_device":true}]`
  → one device, `lastUsed == Date(timeIntervalSince1970: 1765400000)`);
  `everyCallCarriesTheKeyAndTheSignIn` (`apikey` and `Authorization: Bearer old`, path
  `/rest/v1/rpc/my_sessions`); `endSendsTheId` (body `{"id":"<uuid>"}` to `rpc/end_my_session`);
  `endOthersRefreshesOnARejectedToken` (401 then 204 → one refresh, second request carries
  `Bearer fresh`, no sign-out); `aRefusedRefreshSignsOut` (RefusedTokens → `APIError.signedOut`).
- [ ] **Step 2: Run** the CLAUDE.md test command with `-only-testing:CoffeeTests/SessionsTests`: they fail to compile.
- [ ] **Step 3: Implement** `SignedRequests`, then `SessionsAPI`. Decode with `CoffeeAPI.decoder`
  (snake case).
- [ ] **Step 4: Run the full suite** (CLAUDE.md command): it all passes.
- [ ] **Step 5: Commit** with an explicit pathspec: `Coffee/API.swift Coffee/Sessions.swift Coffee/Account.swift CoffeeTests/SessionsTests.swift`.

### Task 4: Coffee names its sign-in

**Files:**
- Modify: `Coffee/Sessions.swift` (`DeviceName`)
- Modify: `Coffee/CoffeeApp.swift` (call it where `PushTokens.shared.follow()` is called, both places)
- Test: `CoffeeTests/SessionsTests.swift`

**Interfaces:**
- Produces: `enum DeviceName { static func name(forModel: String) -> String; static var current: String }`.
  `current` reads `SIMULATOR_MODEL_IDENTIFIER` on the simulator (→ "iPhone Simulator") and
  `utsname.machine` on a device.

- [ ] **Step 1: Failing test** `theModelNamesTheDevice`, with arguments
  `[("iPhone19,4", "iPhone Duo"), ("iPhone99,9", "iPhone")]`.
- [ ] **Step 2: Run:** it fails.
- [ ] **Step 3: Implement.** In `CoffeeApp`: `Task { try? await SessionsAPI.live.name(DeviceName.current) }`
  at launch when signed in and when `signedIn` becomes true. It's best effort: a failure is
  retried at the next launch, and the upsert makes repeats harmless.
- [ ] **Step 4: Run the full suite:** it passes.
- [ ] **Step 5: Commit** `Coffee/Sessions.swift Coffee/CoffeeApp.swift CoffeeTests/SessionsTests.swift`.

### Task 5: The Account screen

**Files:**
- Modify: `Coffee/AccountView.swift` (replace the sign-out Section; the Leaving section stays)
- Modify: `Coffee/Account.swift` (`signOut(everywhere:)` → `signOut()`, scope `.local`; update
  comments that mention "everywhere")
- Modify: `CoffeeTests/SnapshotTests.swift:147` (call `signOut()`)
- Modify: `Coffee/Sessions.swift` (`SignedInDevice.lastUsedText(now:calendar:)`, `label`)
- Test: `CoffeeTests/SessionsTests.swift`

**Interfaces:**
- Consumes: `SessionsAPI.live` (Task 3), `Account.signOut()`.
- Produces: `extension SignedInDevice { var label: String /* name ?? "Unknown device" */; func lastUsedText(now: Date, calendar: Calendar) -> String }`.

- [ ] **Step 1: Failing tests:** `lastUsedReadsByTheDay` ("Last used Today" for 1 minute ago,
  "Last used Yesterday" for 1 day ago, "Last used Dec 6" for 2026-12-06 seen on 2026-12-11, with
  a fixed `en_US` UTC calendar) and `anUnnamedSessionIsAnUnknownDevice`.
- [ ] **Step 2: Run:** they fail.
- [ ] **Step 3: Implement the view.** Section 1: row `HStack { Text("This iPhone"); Spacer(); Button("Sign out", role: .destructive) }`
  → `account.signOut()`. Section "Other devices": `.task` loads `list()` and drops `thisDevice`.
  While loading, a `ProgressView` row; on failure, "Couldn't load your devices"; with none,
  "No other devices". Each row: `Text(verbatim: label)` over a secondary `lastUsedText`, plus a
  borderless "Sign out" behind a `confirmationDialog`. If any remain, the destructive "Sign out of
  all other devices" (confirmed) follows. After every end, reload. `.refreshable` reloads. Footer
  copy as in Global Constraints. Use `Section` and `confirmationDialog` as they are: Apple's
  pattern, nothing custom.
- [ ] **Step 4: Run the full suite:** it passes. Screenshot the simulator (both displays, light
  and dark) with stubbed rows to check the layout.
- [ ] **Step 5: Commit** `Coffee/AccountView.swift Coffee/Account.swift Coffee/Sessions.swift CoffeeTests/SessionsTests.swift CoffeeTests/SnapshotTests.swift`.

### Task 6: Docs say what it does now

**Files:**
- Modify: `coffee.ios` `README.md` ("Signing in": the new screen; Layout table: `Coffee/Sessions.swift`, `supabase/`)
- Modify: `coffee.ios` `docs/superpowers/specs/2026-12-06-coffee-app-design.md:38` (own devices
  only, with a dated note pointing to this plan)
- Modify: dev.tools `docs/superpowers/specs/2026-12-06-coffee-sign-in-design.md` ("Account screen
  (app)": dated amendment; the security-table row "A stolen phone")
- Modify: dev.tools `apps/coffee/worker/README.md` (Supabase project: migration `own_sessions` in
  `coffee.ios/supabase/`, the four functions, the accepted advisor warnings)

- [ ] **Step 1:** Make the edits. Each one says what is, not how it got there.
- [ ] **Step 2:** `grep -rn "everywhere"` across both repos' docs and Swift turns up nothing stale.
- [ ] **Step 3:** Commit each repo with an explicit pathspec. Push dev.tools.

### Task 7: Tom's phone only, then the live test

- [ ] **Step 1:** From a clean checkout of this branch: `scripts/testflight.sh`. The build goes
  to `beta` (Tom) only, and the `julie` group is left alone.
- [ ] **Step 2: Live test on Tom's phone** (follow it to the end; never close it on unit tests).
  Open Account: "This iPhone" shows, and the other devices show with names or "Unknown device".
  Through the connector (read-only), Tom's sessions in `auth.sessions` match the list in count
  and days, and the phone's session now has the name "iPhone Duo". End one other device: its row
  goes, and in the database the row and its refresh tokens are gone. On the second device (see
  Question 2), the next refresh sends it to the sign-in screen. Sign it in again, then use "Sign
  out of all other devices" after the phone has been in the background for over an hour (Review
  Focus 1): only the phone's own session remains. "This iPhone · Sign out" returns to the
  sign-in screen.
- [ ] **Step 3:** Report to Tom with the build number. Update the todo item in
  `claude.agent/todo.md` (### Coffee), and file the push-registration gap from "Not in this plan".
  Julie's build and the merge wait for Tom.

---

## Questions for Tom

1. **Device names: model ("iPhone Duo") or your own name ("Tom's iPhone")?** iOS only gives apps
   the name you chose if Apple grants a special permission, which takes a request form from your
   developer account and a wait. Recommendation: the model, like Google and Netflix show. You each
   only see your own list, and "This iPhone" is always marked.
2. **The live test needs a second device signed in as you.** Do you have a spare iPhone you can
   put the TestFlight build on? Recommendation: yes if you have one. Otherwise I run Coffee on the
   Mac as an iPhone app from Xcode, and you sign in with Apple there once (I'll never sign a
   simulator into an Apple account).
3. **A signed-out device keeps working for up to an hour** (its last access token). Closing that
   gap would mean the Worker checking Supabase on every request: slower, and one more thing that
   can fail. Recommendation: keep the hour, as today, and say so on the screen.

# Offline capture on iOS

[Watch the 80-second recovery test](../docs/ios-recovery.mp4) · [Final iOS draft](../docs/ios-receipt.png) · [Test output](../docs/test-output.txt)

On the iPhone 18 Pro Simulator running iOS 27.3, a 21-second recording survived terminating Expo Go. The first request committed and returned 201. The app deliberately dropped the acknowledgement. Replaying the same ID returned 200. After a further offline/online cycle, the queue was empty and both Rails and the phone showed **one saved entry, one creation event and a CAD 1.05 draft**. Only the connectivity failure was simulated. The local database, app termination and server requests were real. The walkthrough trims idle pauses and closes on a still of the settled draft.

**Today** starts a timer and restores its elapsed time from SQLite. **Pending** shows unsent recordings, retries and conflicts. **Draft** reads totals and inclusion states from Rails. The server and reviewer control billing decisions.

## Launch on a Mac

Install [Xcode](https://apps.apple.com/app/xcode/id497799835) and run it once to complete Apple's setup. Under **Settings → Components**, install an iOS Simulator runtime. See [Expo’s simulator instructions](https://docs.expo.dev/workflow/ios-simulator/) for current requirements.

Use one running LedgerLens server on `http://127.0.0.1:3100`. From the project root on the prepared Mac, run `bin/dev` if it is stopped. In another terminal, run the following commands.

```sh
bin/ios --check
(source .local/env.sh && bin/rails mobile:demo)
(source .local/env.sh && bin/rails mobile:pair)
bin/ios
```

The demo task creates Westhaven if missing and prints its starting balance. The pairing command prints a temporary timekeeper token. Keep it private. Paste it into **Pairing token** and select **Connect** in the simulator. Tokens expire after 24 hours. The app stores the session in SecureStore.

On another native host, run `bin/rails mobile:pair` in the configured Ruby environment. With the Docker server, use `docker compose exec app bin/rails mobile:pair`. The launcher uses the host’s Node 24, installs the locked dependencies if missing and starts Expo on localhost. Pairing is restricted to emulator loopback addresses. Do not expose the development server publicly.

## Reproduce a lost acknowledgement

The **Connection test** controls in **Pending** appear in a development build. They are scoped to the paired account and persist through a restart. They let the simulator reproduce a connection failure while the Mac keeps serving the JavaScript bundle and the review desk.

1. Pair as Alex Morgan. If already paired, use **Pending → Refresh matters** to fetch the list. Check Westhaven’s starting total. In **Pending**, turn on **Simulate offline** and **Drop next reply**.
2. Open **Today**. Select **Westhaven / Service agreement**, enter **Review client terms** (or another unused fictional note), start the timer and wait several seconds.
3. Force-quit the app from the app switcher. Reopen the same Expo project. Check that the timer includes the time spent closed. Choose **Stop and save**. Verify that **Pending** shows one UUID.
4. Turn **Simulate offline** off. The server commits the entry and the client discards the acknowledgement. The app automatically pauses sync again so you can inspect both sides. Verify a single entry by its note in [Billing history](http://127.0.0.1:3100/history).
5. Once the retry delay has passed, turn **Simulate offline** off. The queue should empty. Go offline and reconnect one more time. Confirm that exactly one server entry and one creation event still exist. Open **Draft** to verify the total.
6. For an account-switch check, pause sync with a new upload pending and use **Switch account**. Pair with a token from `IDENTITY=north-timekeeper bin/rails mobile:pair`. Alex's recording must stay hidden. Pair as Alex again, disable the simulation and let the upload finish.

The following commands reproduce the process interruption from the recording on a Mac with one booted simulator and the project served by Expo on port 8081. Run them during step 3. The first command stops Expo Go on that simulator.

```sh
xcrun simctl terminate booted host.exp.Exponent
xcrun simctl openurl booted exp://127.0.0.1:8081
```

After step 5, run the server check below. If the note has been used before, choose a unique note for a new run and supply it with `DEMO_NOTE`. The task checks the single matching entry and creation event, the recorded rate and the change in draft cents. It leaves other work intact.

```sh
(source .local/env.sh && bin/rails mobile:verify_demo)
```

Start recording after pairing so no token appears. Leave both switches off after the demo. The session is restricted to simulator loopback. Physical device testing was outside this run.

## Data and retries

The owner key combines server, workspace and membership. Starting writes the UUID, matter, owner and timestamp immediately. Stopping saves the end time and original JSON payload in one SQLite transaction. If the clock moves backward, the timer remains active. A successful acknowledgement marks the capture synced and removes its upload in another transaction.

Launch, connectivity changes, app activation, due retries and manual retry reuse the original payload. Transient errors trigger capped exponential backoff. A 429 stores the longest Retry-After deadline per account in SQLite using seconds or an HTTP date. The pending list takes the later of each entry’s retry time and the account deadline. Uploads added during a cooldown, draft refreshes and manual retries respect it across restarts. Other accounts remain independent. A 409 stays visible for human investigation. Unsent work survives switching accounts.

## Test evidence

From `mobile/` with Node 24, run `npm ci` if dependencies are absent, then `npm test`, `npm run typecheck` and `npm run check:bundle`. From the Rails directory, `bin/smoke` includes a [live local API test](test/live.mjs) when Node 24 is available. The test starts a timer in a child process and kills it without closing SQLite. It then reopens the file, simulates an outage, resends the original upload after losing a successful reply and checks one CAD 45 server charge and one creation event.

TypeScript, iOS export, seven SQLite tests and the local HTTP test passed. A regression test returns 429 with a 90-second delay, closes and reopens SQLite, then adds a second entry ten seconds into the wait. Neither upload goes out early, another account still syncs and both originals clear at the deadline. A separate test checks malformed headers and HTTP dates.

The [Node process test](test/live.mjs) and the [manual Simulator walkthrough](../docs/ios-recovery.mp4) are independent. The Node test uses a 15-minute fictional interval and checks CAD 45. The native run used Expo SQLite and SecureStore with the actual elapsed 21 seconds. Neither test makes a request to Clio.

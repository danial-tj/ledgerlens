# Canadian Clio Manage trial

The two examples in [Imports](http://127.0.0.1:3100/imports) run locally. **Import sample activities** uses fictional records with known intervals. **Try Clio sample** reads two [Clio-shaped records](../db/samples/clio.json) with calendar dates and durations. Running either sample makes no request to Clio. Both can be repeated without adding charges.

![Local and simulated Clio activities separated by source](imports.png)

## Live verification

On December 25, 2026, a Canadian Clio Manage trial granted LedgerLens **Activities – Read** through OAuth. The trial contained one fictional client, one private non-billable matter and two time entries excluded from invoices. LedgerLens queried only the mapped matter and user. The first import and two manual syncs returned the same two activity IDs.

| Time entered in Clio | Hours shown in Manage | Seconds received from the API | LedgerLens |
| --- | --- | --- | --- |
| 20 min | 0.34 h | 1,200 | 20 min |
| 45 min | 0.75 h | 2,700 | 45 min |

The imported durations totalled **1 hr 5 min**. The displayed decimal hours in Manage were rounded. LedgerLens used the source seconds. The mapped local matter had no billing entries or reviews after the check.

The Imports page puts the connected source first. Its total excludes samples, records from other mappings and entries absent from the last full import. If Clio hides any current duration, LedgerLens shows the entry count and withholds the total. **Connection settings** contains the reconnect and local disconnect controls.

Automated tests use simulated responses for refresh, pagination, rate limits, source edits, missing records, signed notifications and renewal. The live trial used manual sync with webhooks disabled. No account, private identifiers or developer credentials are included in the project archive. The local identity switcher is for fictional test records only. Keep Rails on loopback.

## Register the test app

1. Open the [Canadian Clio Manage form](https://www.clio.com/en-ca/signup-select/?product=manage) when ready. The [developer guide](https://docs.developers.clio.com/handbook/getting-started/get-a-developer-account/) gives you seven days after signup. Its [CA referral link](https://www.clio.com/signup/?country=ca&referral_code=api-dev) specifies Canada in the URL but displayed a US/Global footer during setup. The button in LedgerLens opens the Canadian site directly. Confirm the account’s region in Manage before connecting. Creating an account requires your contact information and acceptance of Clio’s terms.
2. In the Canadian Manage account, create a fictional company and a private matter. Clear **This matter is billable**. Add two entries of 20 and 45 minutes for the same user, keeping both off invoices. [Clio’s sample data guide](https://docs.developers.clio.com/handbook/build-your-app/populating-your-manage-account-with-sample-data/) provides an alternative. Use the numeric ID from the matter dashboard URL and the user ID from the profile settings link. The matter display number is a separate field.
3. Open the [Canadian Manage developer portal](https://ca.developers.clio.com/) with the trial account. Create a [Manage application](https://docs.developers.clio.com/api-docs/clio-manage/applications/). Use the values below for the native Mac server. Review the developer terms in the portal. If it requires a public website, use your own project page. Keep the local identity switcher private.

| Field | Suggested value |
| --- | --- |
| Name | LedgerLens |
| Description | Review fictional time entries and compare imported durations with a local billing draft. No billing decisions are sent to Clio. |
| Website | `http://127.0.0.1:3100` for this local development setup |
| Redirect URI | `http://127.0.0.1:3100/clio/callback` |
| Initial permissions | Activities read access |
| Region | Canada, using [the CA Manage host](https://docs.developers.clio.com/handbook/getting-started/regions/) |

## Connect locally

Use the native server from the project folder. Run `bin/dev` if the app is stopped. In a second terminal, run the following command.

```sh
bin/configure-clio
```

The helper asks for the client ID, client secret, matter ID and user ID. It hides the secret as you type. Settings live in `.local/clio.json` as a plaintext file readable and writable by the current OS user only. Git, Docker builds and the project archive exclude it. Keep it out of screenshots and chat. Running the helper sends no requests.

1. Open [Imports](http://127.0.0.1:3100/imports) as **Maya Patel** at **Alder Legal**. Use the same browser and host for the full [OAuth flow](https://docs.developers.clio.com/api-docs/clio-manage/authorization/). Switching between `localhost` and `127.0.0.1` loses the session.
2. Choose **Connect Clio**. Check that the account, region and permissions are correct before approving. A state value binds the callback to the current session, reviewer and mapping for ten minutes. The server stores encrypted access and refresh tokens. The native development key lives in `tmp/local_secret.txt`. Reconnect if that key is lost.
3. Check **Connected · CA**, the last full import time, record IDs and durations. The local mapping pairs one trial matter with **Aster Works / MAT-1043** and the trial user with **Alex Morgan**. The importer never sends entries, rates or review decisions to Clio.
4. Select **Sync Clio** twice. The same IDs should appear once each. Edit a fictional description in Manage and sync again. Expand **Source changed** to compare the original. An absent activity stays visible with a warning. The draft total and exact-interval review count should remain unchanged.
5. **Connection settings → Disconnect locally** removes the connection and keeps imported snapshots. Revoke the grant separately in Manage. A different trial mapping requires disconnecting before reconnecting.

### What the importer checks

The [v4 activity endpoint](https://docs.developers.clio.com/clio-manage/api-reference/) is filtered to `TimeEntry`, one matter and one user. The [client](../app/services/clio/client.rb) requests up to 200 rows at a time in ascending ID order, follows [pagination links](https://docs.developers.clio.com/api-docs/clio-manage/paging/) on the same regional host and stops with an error after 100 pages. The current API reports time-entry `quantity` in seconds. Older API versions up to 4.0.3 used hours. This client uses the current default. A hidden quantity remains unknown.

The [reconciler](../app/services/clio/reconcile.rb) validates the full result before marking previous IDs absent. The original snapshot and latest values are kept separately. A calendar date plus duration cannot locate a call on a timeline. The app never infers work intervals from when a record was created or updated.

### Optional background updates

The native launcher starts one watcher if configured at launch. Restart `bin/dev` after first setup for automatic checks. Alternatively, in a project terminal with the Ruby environment active, run `bin/rails clio:tick` once or `bin/rails clio:watch` continuously. The watcher checks once a minute, refreshes a full snapshot every six hours and defers failed attempts for 15 minutes. Manual sync works without the watcher.

[Webhooks](https://docs.developers.clio.com/guides/clio-manage/webhooks/) are off by default. If you have a separate HTTPS endpoint that forwards only `POST /clio/events/<key>` with the exact body and signature headers, grant the additional Webhooks permission and set `CLIO_WEBHOOK_ORIGIN` to its HTTPS origin. Keep the rest of this development app private. No relay is provisioned here. A manual sync then registers an activity subscription. Only subscription creation and renewal write to Clio. The receiver confirms the challenge, validates HMAC-SHA256 on the raw body and requests a full re-read. Repeated or out-of-order events cannot directly mutate a charge. The watcher renews a 28-day subscription within its final three days.

For custom native settings, environment values take precedence over the local file. Set `CLIO_REGION` (CA, US, EU or AU), `CLIO_CLIENT_ID`, `CLIO_CLIENT_SECRET`, `CLIO_REDIRECT_URI`, `CLIO_MATTER_ID` and `CLIO_USER_ID` in the Rails process. The stock Docker stack is intended for self-contained examples. It does not mount the private settings or persist the native development key.

[Integration tests](../test/integration/clio_test.rb) · [Local setup test](../test/system/clio_setup.py) · [Permission reference](https://docs.developers.clio.com/api-docs/clio-manage/permissions/)

# Linking ChatGPT on iOS

The default build works without an OpenAI client. It shows setup information instead of starting an invalid login. ChatGPT is an optional account for Ask Huushold on one device. Your iCloud identity controls your household.

## Use your own OpenAI API key

This needs no OpenAI approval and no domain. In **Household settings → Use my own API key**, paste a key from [platform.openai.com/api-keys](https://platform.openai.com/api-keys). Huushold checks it with OpenAI and keeps it in this iPhone's Keychain only. It is never synced or shared with the household, and nothing is built into the app. Then pick a model; `gpt-6.1-terra` is suggested, and the app asks it for low reasoning effort so it answers quickly. A key restricted to the Responses API can't list models, so you type the model name instead.

In Ask Huushold, choose **Use my OpenAI key** from the menu above the message field. Requests go directly from the phone to OpenAI and are billed to the key's API account. Each person adds their own key on their own phone. Set a monthly budget on the key's project.

## What OpenAI can do

With an API key or the ChatGPT plan, Ask Huushold acts instead of drafting. It uses function calling (`Ask/Agent.swift`, `Ask/AgentClient.swift`) to create, change, complete and delete tasks and their steps, create, rename, pin and delete lists, add, check, edit and remove list items, create, change, pause, finish and delete cleaning routines, and save or remove memories. It does this right away, without asking first.

- **What is sent:** each question sends the chat's open and recently completed tasks, all lists with their items, the routines, the household memory and the last few messages. Records are named with short refs such as `t3` and `l2.5`, not their IDs. A household chat never sees or changes private items. A private chat sees both, and what it creates is private.
- **What the user sees:** every change is listed under the reply. **Undo** puts back everything that reply changed, except records someone has edited again since. History lists the changes as made by "Huushold AI for <name>".
- **First use:** asks once whether OpenAI may manage the household.
- **Photos:** in Ask Huushold and Quick capture, **+ → Scan a document** or **Choose photos** attaches up to 4 images. They are resized to 1600 px, sent as JPEG with the question, and never stored in the chat or iCloud. The chat only notes how many photos were sent. Each round of tool calls resends them, so photo requests cost more.
- **Brain dump:** with OpenAI set up, Quick capture's **Sort it out** files everything (tasks, list items, routines, memories) with extra capture instructions, and shows the change list with Undo. It is also recorded in the household or private chat. Without OpenAI, lines become tasks to review, or **Save to memory** keeps each line as a memory.
- **Speaking:** what is said while holding the middle button is written down on the iPhone, and only the text is sent, with the same notes as a question in the chat. The assistant has all its tools, web search included (`ChatGPTClient.Intake.spoken`), and it is recorded in the household or private chat.
- **Memory suggestions:** after a task is completed, the celebration screen asks OpenAI for up to two facts worth keeping, with a structured JSON response. Nothing is saved until the person taps Remember. This only runs once they have agreed to send household data.
- **Briefing:** the **What should we do?** button on Home opens a summary in two groups, "Today" and "Soon". Each item opens what it is about, and some carry a request ready for Ask Huushold. With OpenAI (and the person's agreement) one structured request writes it from the household notes, including private items, since only this person sees it. Otherwise, or if that request fails, the app builds it from due dates, routines and grocery lists (`BriefingMaker.local`). A briefing is reused for 30 minutes unless refreshed, and nothing is posted to the chat.
- **Memory topics:** memories have an optional topic and date added. The AI files each memory under a topic, reusing existing spellings, and can correct memories with `update_memory`. Household memory can be searched, filtered by who can see it, and browsed by topic.
- **Limits:** at most 10 rounds of tool calls per question. Household settings and member names can't be changed. The on-device assistant still makes drafts to approve.

## Enable the system sign-in sheet

1. Request [OpenAI partner access](https://openai.com/form/sign-in-with-chatgpt-interest/) and [register a public client](https://developers.openai.com/siwc/request-client-id) in your OpenAI Platform organization. Request separate permission for plan use if needed. This build follows the [iOS direct callback guide](https://developers.openai.com/siwc/native-mobile). It uses no client secret and no OAuth server.
2. Choose a domain you control. Register its exact HTTPS callback, for example `https://signin.example.com/oauth/chatgpt/callback`. Use a separate client for staging if appropriate. Create `Config/Local.xcconfig` with the public identifiers below and replace the example values. Keep API keys and client secrets out of the app.

```xcconfig
CHATGPT_CLIENT_ID = oaiapp_your_public_client_id
CHATGPT_CALLBACK_HOST = signin.example.com
CHATGPT_PLAN_USAGE = NO
```

3. Enable **Associated Domains** for the signed app. The project already sets both `applinks` and `webcredentials` for the configured host. Serve the following JSON over HTTPS without redirects at `https://signin.example.com/.well-known/apple-app-site-association`. Replace both sample IDs with your application identifier prefix and actual bundle ID, as described in [Apple's domain association guide](https://developer.apple.com/documentation/xcode/supporting-associated-domains). Exclude callback query strings from server and analytics logs in case the browser falls back to the website.

```json
{
  "applinks": {
    "details": [{
      "appIDs": ["PREFIX.app.huushold"],
      "components": [{ "/": "/oauth/chatgpt/callback" }]
    }]
  },
  "webcredentials": { "apps": ["PREFIX.app.huushold"] }
}
```

4. Install a signed build on a device and choose ChatGPT in settings. Before publishing, use a test account from the OpenAI Platform organization that registered the app. Check cancellation, successful return, relaunch and disconnect.

## Optional plan usage

Keep `CHATGPT_PLAN_USAGE = NO` until OpenAI confirms this client can use the direct Responses grant. The public [registration and scope reference](https://developers.openai.com/siwc/token-sharing-open-source/sign-in) documents this grant for open-source clients. Confirm the scope, resource and refresh contract for your approved mobile integration before enabling it. This app uses a registered HTTPS callback. Dynamic registrations that require a local HTTP loopback listener are a separate flow.

With approval, set `CHATGPT_PLAN_USAGE = YES` and rebuild. The user must opt in. Huushold requires granted `resource.invoke` and `chatgpt.tokens.use.direct` scopes before it can return a bearer token. Plan usage can be paused on this device. To remove an authorization at the provider, use ChatGPT settings. [OpenAI describes which plans participate and how to set limits](https://help.openai.com/en/articles/20001542-using-your-chatgpt-plan-in-other-apps-and-sites).

The app uses AuthenticationServices, PKCE, a per-login state and nonce, issuer discovery, and Apple Security to verify RS256 identity signatures and claims. Account data and rotating tokens stay in one device-only Keychain record. The app attempts refresh-token revocation during disconnect and reports if it could only sign out locally.

Run `IdentityTests` for offline checks. Real sign-in, approval or refusal of plan use, inference, token rotation, revocation and callback domain association still need testing with a provisioned app and approved client.

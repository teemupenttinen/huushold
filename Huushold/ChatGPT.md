# Linking ChatGPT on iOS

The default build works without an OpenAI client. It shows setup information instead of starting an invalid login. Each person can connect a ChatGPT account on their own iPhone. The account connection stays on that device. Both household members can see the questions and replies you send in Huushold. Your iCloud identity controls your household.

## Use your own OpenAI API key

This needs no OpenAI approval and no domain. In **Household settings → Use my own API key**, paste a key from [platform.openai.com/api-keys](https://platform.openai.com/api-keys). Huushold checks it with OpenAI and keeps it in this iPhone's Keychain only. It is never synced or shared with the household, and nothing is built into the app. Then pick a model; `gpt-6.1-terra` is suggested, and the app asks it for low reasoning effort so it answers quickly. A key restricted to the Responses API can't list models, so you type the model name instead.

In Ask Huushold, choose **⋯ → Answers from → My OpenAI key**. Requests go directly from the phone to OpenAI and are billed to the key's API account. Each person adds their own key on their own phone. Set a monthly budget on the key's project.

## What OpenAI can do

With an API key or the ChatGPT plan, Ask Huushold uses function calling (`Ask/Agent.swift`, `Ask/AgentClient.swift`) to manage household tasks, steps, notes, list items, routines, dates and memories. Direct commands can change the board immediately. The first request asks for permission to send household context to OpenAI and manage the board.

- **Context** includes open and recently completed tasks, recent task comments, active notes and their contents, routines, household memory, saved dates, available calendar information, summaries of eligible archived notes and recent messages from the current chat. The app uses short references such as `t3` and `l2.5` for records. Legacy personal records stay out of chat history, requests and tool actions.
- **Task discussions** mix comments, questions and replies in one thread. A regular comment never starts an AI request. Tap **Ask Huushold** or type `@Huushold` to invite the assistant for one message. In a task chat, the assistant can propose steps or a due date for either partner to review and accept.
- **Changes** appear under the reply. **Undo** restores the records changed by that reply unless someone edited them again. Household History records the changes as made by “Huushold AI for <name>”.
- **Drafts and photos** stay on this iPhone until you send them. In Ask Huushold and Quick capture, use **+ → Scan a document** or **Choose photos** to attach up to four images. The app resizes them to at most 1,600 pixels on the long side and sends them as JPEGs with your question. Chat history records only the photo count. Each round of tool calls resends the images, which can increase the cost.
- **Quick capture** uses **Sort it out** to file tasks, list items, routines and memories. The changes appear with **Undo** in the general household chat. Without OpenAI, you can review tasks or use **Save to household memory** to keep each line as a memory.
- **Speaking** while holding the middle button transcribes your words on the iPhone. The app sends the transcript with the same household context as a typed question. The assistant can use its tools, including web search (`ChatGPTClient.Intake.spoken`). The question and reply appear in the general household chat.
- **Suggestions on Home** use a separate request when daily suggestions are enabled (`ahead.ai`). The app checks household information once a day and when opened with new tasks (`SuggestionRunner`, `LookingAhead`, `AheadWriter`). It saves suggestions in `LookingAhead.json` on this iPhone. After a failed request, it keeps the previous suggestions and retries after an hour. This request adds no chat messages.
- **Household memory** supports search and browsing by topic. The assistant can file memories under an existing topic or correct them with `update_memory`.
- **Limits** include up to ten rounds of tool calls per question. The assistant cannot change household settings or member names. The on-device assistant still offers drafts for approval.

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

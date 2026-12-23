# Meta Work Assistant — Product & Technical Plan

Name: **Huushold**

## 1. Problem

In a relationship or household, much of the work is *meta work*: noticing that something needs doing, remembering it, planning it, deciding, delegating, and following up. Examples include birthday gifts, booking the dentist, renewing insurance, school forms, planning the holiday, and making sure groceries cover the week's meals.

This work is:
- **Invisible.** Only the result shows (the gift exists), never the effort (noticing, researching, reminding).
- **Lopsided.** It tends to land on one person by default, who becomes the household "project manager".
- **Tiring in a particular way.** Tasks stay open in your head, and nobody else sees them.

Generic to-do apps track *execution* only. Nothing makes the *thinking* part visible, shareable, and rewarding.

## 2. Goals

1. **Get it out of one head.** Capturing a task should take a few seconds and cost no effort, ideally by chatting with an AI.
2. **Make the invisible visible.** Show the noticing, planning, and follow-up as work, not only the final action.
3. **Share ownership, not only tasks.** A partner can take on a whole area (for example "kids' healthcare"), from noticing to finishing, rather than only the "go buy it" step.
4. **Let AI do the meta work.** Breaking a task down, researching, drafting messages, remembering recurring things, and nudging people.
5. **Make finishing feel good.** Completing tasks should be satisfying for each person and for the pair.

Non-goals (v1): full family-calendar replacement, finance tracking, chores for children, scorekeeping meant to blame anyone.

## 3. Core concepts

| Concept | Description |
|---|---|
| **Board** | A shared space for a household or relationship. Has members (2+). A user can belong to several boards (home, aging parents with siblings). |
| **Area** | A long-lived area of responsibility, for example "Car", "Kids' school", "Gifts & occasions", "Home maintenance". Each area has an **owner**. |
| **Task** | A unit of meta work. Has a lifecycle (below), an owner, an optional due date, recurrence, and subtasks. |
| **Lifecycle phases** | `Notice → Plan → Do → Follow-up`. Each phase can be owned and credited separately. This is how invisible work becomes visible. |
| **Recurring rhythm** | Things that come back (yearly inspection, monthly bill, birthdays). The AI suggests these, and the board remembers them. |
| **Load** | An estimated mental-load weight per task (S/M/L, AI-suggested). Used for the balance view, never for blame. |
| **List** | A shared checklist, like a checklist in Apple Notes: groceries, packing, a to-do list for the weekend. Light: items have no load, phase or owner unless someone wants one. |

### Why areas and phases matter
Most of the load is in *noticing and planning*. If a partner only does "Do", the load hasn't really moved. Making areas and phases ownable lets a couple hand over *a whole area*, which is what actually takes the weight off.

### 3.1 Shared lists

Tasks are for meta work that needs an owner and follow-through. Lists are for everything quick: *"milk, nappies, coffee"*, *"pack for Lapland"*, *"things to fix before guests come"*. Both are needed. Forcing a grocery item to be a task with a phase and a load would make the app feel heavy.

**Kinds of list**
- **Standalone list:** Groceries, Weekend to-dos, Gift ideas. Can be pinned to the top of the board.
- **List attached to a task:** "Pack for Lapland" lives inside the task "Christmas trip". The task card shows progress (*18/30 packed*), and the task can be completed when the list is done.
- **Template:** a reusable list, for example "Packing: weekend at grandparents'" or "Before we leave the house". *Use template* makes a fresh copy. *Uncheck all* resets a list that is used again and again.

**Checklist behaviour like Apple Notes**
- Type and press Enter for the next item. Paste a column of lines and each line becomes an item. Pasting a checklist from Apple Notes keeps its items.
- Ticked items move to the bottom (on/off for each list). Drag to reorder. Indent for sub-items. Swipe to delete. Headings to group items ("Clothes", "Kids", "Car").
- Live editing together: you see your partner tick "coffee" in the store in real time, with a small "Mikko is here" indicator.
- Mention someone on an item: "@Mikko: chargers". The item shows up in that person's view.
- Undo for every action, and recently deleted items can be restored.

**Bridging lists and tasks**
- **Turn into a task:** an item that grows ("fix the tap" → needs a plumber) becomes a task with an owner, an area and a phase, and keeps a link back to the list.
- **Tasks can produce lists:** the AI's "Break it down" can make a checklist inside a task instead of separate steps.

**AI and memory**
- "Make a packing list for 4 days in Lapland with a 3-year-old": the AI drafts the list with headings, and you edit it.
- The household memory adds learnings: *"Last trip you forgot Ella's blanket and the car charger"* puts them on the list automatically, marked as coming from memory.
- Groceries are sorted by store section. Duplicates are merged ("milk" + "Milk 2x").
- Siri and Shortcuts: "Add coffee to groceries". MCP for Claude/ChatGPT: `list_lists`, `add_items(list, items[])`, `check_items`, `create_list_from_template`.

**Satisfaction, kept light**
A tick has a small, crisp animation. Finishing a whole list ("All packed") gets one bigger moment. Lists don't count toward load points, because they are the light part of the work.

**Apple Notes itself:** Notes has no public API for syncing, so the app does not sync with Notes. Moving over is supported by pasting and by the iOS share sheet ("Share to Huushold").

### 3.2 Household cleaning (routines)

Cleaning is mostly physical work, but around it sits a lot of meta work: remembering when the sheets were last changed, noticing the bathroom is due, deciding who does what. That meta part is what lands on one person. The app should take it over completely, so cleaning just shows up when it's due and gets split fairly.

Cleaning chores are **routines**, not tasks. They have no phases. They don't go on the board. They live in their own **Home** tab, and today's chores also show in the Today view and the widget.

**A routine has**
- **Room(s):** Kitchen, Bathroom, Bedroom, Whole home…
- **Rhythm, not a date:** "about every 7 days", with flexibility (±2 days). The clock restarts when it's actually done, so it never piles up as "overdue since March".
- **Effort:** quick (5 min), normal (20 min), big (1 h+).
- **Who:** a fixed person, *alternate* (the other person's turn next time), *weekly rotation*, or *anyone*.
- **Pause:** when travelling or ill. The routine just waits.

**Freshness instead of overdue**
Each routine and each room has a freshness bar that slowly runs down from full to "due" to "past due". The home gets an overall score ("Home 86% fresh"). This shows the state of the home calmly, without red warnings.

**Getting started takes a minute**
Tell the AI about your home ("2-bedroom flat, a dog, a 3-year-old, a robot vacuum"). It suggests a starter set of routines with rhythms, for example: weekly vacuuming (skipped if there's a robot vacuum), bathroom every week, bed sheets every 2 weeks, fridge every month, oven every 3 months, windows twice a year. You accept, edit or remove each one.

**Cleaning sessions**
- "We have 30 minutes": the AI picks the most overdue routines that fit, and splits them between both of you by turn and effort.
- A shared **Live Activity** on the lock screen shows "Sunday reset 5/9" while both of you tick things off. At the end the home's freshness fills up, with one satisfying moment for the pair.
- Ticking off: in the app, from the widget, from the Watch, or with Siri ("I vacuumed").

**Fairness without scorekeeping**
- The balance view shows two separate things: **mental load** (meta-work tasks) and **cleaning time** (minutes from completed routines). They are kept apart because they are different kinds of work. Neither turns into a leaderboard.
- In the weekly check-in, the AI can suggest rebalancing ("Anna did most of the bathrooms this month: switch the bathroom to alternating turns?").

**Memory and integrations**
- The household memory keeps cleaning facts: "the oven cleaner is under the sink", "the robot vacuum runs daily", "use the grey cloth for the steel surfaces".
- No calendar events for routines by default (they would clutter the calendar). Optional: a calendar event for the weekly cleaning session.
- Running low on supplies can add an item to the grocery list ("dishwasher tablets").

**Kids (later):** small age-appropriate routines for a child, with their own simple view and ticks. This is outside v1.

## 4. Key user flows

1. **Brain dump → structured tasks**
   User types or says: *"Mom's 70th is in March, the car needs winter tires, and we never booked the daycare parent meeting."*
   The AI creates 3 tasks, assigns each to an area, suggests due dates, breaks the birthday into subtasks, and asks one clarifying question if needed.

2. **Weekly check-in (the ritual)**
   A short guided session, alone or together: what's done (celebrate), what's coming up, what's stuck, and who takes what. The AI prepares the agenda. About 10 minutes.

3. **Handover**
   "Can you take the car area?" The partner accepts, and the area moves together with its history, notes, and recurring tasks, so nothing needs re-explaining.

4. **AI does the task**
   On a task: "Draft the email to daycare", "Compare 3 winter-tire options under €400", "Make a packing list". The AI output is attached to the task.

5. **Nudges**
   Gentle, AI-written reminders that respect a quiet-hours setting. They go to the owner, not as a "your partner is waiting" guilt trip.

6. **Complete → reward**
   See section 6.

## 5. AI integration

### 5.1 Built-in assistant (in-app)
- Chat panel on every board and every task.
- Capabilities: capture/parse, breakdown, prioritise, draft messages, research (web), suggest recurring items, summarise the week, suggest a fairer split.
- Implementation: **OpenAI Responses API** with function calling over the app's own tools (`create_task`, `update_task`, `list_tasks`, `assign`, `complete`...). Billed to the user's ChatGPT plan through **Sign in with ChatGPT** when they have connected an eligible plan, otherwise to Huushold's allowance (5.6). The provider stays behind an interface, so Claude can be added later for requests Huushold pays for.

### 5.2 External assistants (ChatGPT, Claude, etc.)
Users should be able to manage the board from the AI they already use.

- **Primary path: an MCP server.** The Model Context Protocol is supported by Claude (desktop, web, mobile, Claude Code) and by ChatGPT (apps/connectors). One MCP server gives broad reach.
  - Tools: `list_boards`, `list_tasks(filter)`, `create_task`, `update_task`, `complete_task`, `assign_task`, `get_weekly_summary`, `add_note`, `list_lists`, `add_items`, `check_items`, `create_list_from_template`, `list_routines(due_only)`, `log_routine`.
  - Resources: board snapshot, area list.
  - Auth: OAuth 2.1, per user. The assistant acts *as that user* with their board permissions.
- **"ChatGPT DOT" / "Claude Duet":** I could not confirm what integration surface these offer. If they are shared or multiplayer assistant modes, the MCP server is the likely connection point. **Check their docs before committing.** The architecture below keeps the integration layer separate so adding one more adapter stays cheap.
- **Fallbacks:** a plain REST API with tokens, and an email/inbound-message capture address (`board@…`) for forwarding things like school emails.

### 5.3 AI principles
- **AI suggests, humans confirm** for anything that assigns work to *another* person.
- Every AI change is visible in the activity log with "via Claude/ChatGPT".
- No AI judgement of who is "doing less". The balance view shows data, and the AI wording stays neutral and solution-oriented.

## 5.4 Shared household memory ("the brain")

The board keeps a memory that belongs to the *household*, not to either person. It holds what the couple knows together, so neither has to be the one who remembers.

**What it remembers**
| Kind | Examples |
|---|---|
| Facts | "Mom loves gardening", "Ella's dentist is Dr. Lehto", "Winter tires are stored at the tire shop" |
| Rhythms | "Home insurance renews in January", "Tires swapped around mid-October last year" |
| Agreements | "Max €50 for sibling gifts", "Mikko owns the Car area", "No nudges after 21:00" |
| What worked | "Restaurant X fits 12 people and has a kids' menu", "Booking the dentist online is faster than calling" |

**How it learns (always with consent)**
- When a task is completed, a check-in ends, or someone chats with the AI, the AI proposes memory cards: *"Remember that the tires are stored at the tire shop?"* One tap keeps it and one tap dismisses it. Nothing is stored silently.
- Both partners see new memories in the activity feed, and either can edit or forget one.
- Each memory shows where it came from (the task, chat or check-in) and who confirmed it.

**How it is used**
- Each AI call gets the relevant memories as context, so drafts, breakdowns and suggestions are specific ("Book at the same restaurant as last year?").
- Recurring work gets pre-created. A task that comes back reuses last time's steps and notes.
- New tasks go to whoever owns the area, and agreements (budgets, quiet hours) are respected.
- Load estimates are calibrated from how long similar tasks took before.
- External assistants get the same memory through MCP (`recall(query)`, `remember(fact)`). Claude or ChatGPT then draw on the couple's shared context, which their own memories are not: those belong to one person each.

**Guardrails**
- **Facts about the household, never judgements about people.** No "Mikko tends to procrastinate" profiles. This is a hard rule in the extraction prompt and is checked on output.
- Visibility for each memory: shared, or private to one member (surprise gifts).
- Sensitive categories (health, money) are flagged, and an AI call gets them only when the task needs them.
- Memories go stale. Rhythms and "what worked" items that haven't been confirmed for a long time are marked as old.
- Memories are stored in the app's database and retrieved when needed. Nothing is used to train a model. Full export and delete.

**Implementation**
- `memories(id, board_id, kind, text, subjects[], area_id?, visibility, sensitivity, source_type, source_id, confirmed_by, created_at, last_used_at, stale_after)`.
- Retrieval v1: filter by area and subjects (a household has hundreds of memories, not millions). v2: pgvector embeddings for semantic recall.
- Extraction: after each completed task, check-in or chat, an LLM call returns *candidate* memories. They are deduplicated against existing ones and shown as cards.

## 5.5 Calendar & Reminders (Apple first)

**Principle:** the board is the single place where tasks live. Calendars get only things *with a time*, and nothing gets ticked off in two places.

### What goes to the calendar
| Board item | Calendar entry |
|---|---|
| Appointment (dentist, tire swap at 10:00) | Timed event, with location and a link back to the task |
| Hard deadline (insurance renews 15 Jan) | All-day event on the due date |
| Planned work block ("Plan Mom's 70th, 30 min") | Timed event, which the AI suggests in a free slot |
| Weekly check-in | Recurring event for both partners |
| Tasks with no date | Not sent. They stay on the board. |

Each member chooses: **my items only**, or **the whole household**.

### How it reaches Apple Calendar
1. **MVP: EventKit, directly on the device.** With the user's permission, the app keeps a "Huushold" calendar (or a calendar the user picks) in sync. Each member's phone writes that member's chosen items, so they appear in Apple Calendar on all their devices through iCloud. Changes show up instantly, and moving an event in Calendar moves the task's time on the board.
   - Asks only for the access it needs. On iOS 17+ the app can ask for *write-only* access when it doesn't read calendars, and asks for full access only when the user turns on reading free time.
   - Sync runs when the app opens, after changes, and in the background (background refresh, and silent push when the partner changes something).
2. **Fallback: subscribed calendar feed (ICS).** A private `webcal://` URL for calendars on devices without the app (a work Mac, Outlook, Google). One-way, and refreshes slowly.
3. **Google Calendar:** the official API with OAuth, for members whose main calendar is Google.
4. **Not recommended:** writing to iCloud over CalDAV. It needs an app-specific password, which is a bad and fragile experience.

### Is Apple Reminders integration needed?
**Not for the MVP, and not by default.**
- **Duplication:** a task that lives on the board *and* in Reminders gets ticked off in one place and stays open in the other. Keeping the two in sync is exactly the kind of meta work the app is meant to remove.
- **The app already covers what people use Reminders for:** a nudge at the right time and place, Siri capture, and the Apple Watch (see 8.1).
- **Optional later:** a "mirror my Doing tasks to Reminders" setting for people who live in Reminders, through EventKit. Ticking a task off in Reminders completes it on the board. Off by default.

### Reading calendars (later, opt-in)
Reading your calendars lets the AI notice meta work ("dentist on Tuesday: arrange who takes Ella to daycare?") and suggest work blocks in free time. Only busy and free time plus event titles are read. Opt-in per calendar.

## 5.6 Whose AI: built-in or the user's own subscription

**Update (Dec 2026): the answer differs by provider.**
- **ChatGPT: possible, with approval.** OpenAI's *Sign in with ChatGPT* works in mobile apps (sign-in through the system browser, then back to the app). Apps that OpenAI has *approved* for plan usage can run eligible AI requests on the user's Go, Plus, Pro or Business plan. Users can also sign in without letting the app use their plan. Commercial plan usage is limited to approved partners, and at least one developer has reported an unresolved iOS callback problem, so test it early.
- **Claude: not possible.** *Sign in with Claude* (beta, Dec 2026) is identity only: name and email, never plan usage. Anthropic's terms forbid third-party apps from using consumer-plan login tokens for AI calls.
- Connecting a ChatGPT account does **not** give Huushold access to the user's ChatGPT conversations or memories. The household memory stays Huushold's own (5.4).

**Decision: Sign in with ChatGPT from the start (MVP).**

**How it works in Huushold**
- **Onboarding:** after the household is set up, each member sees "Connect ChatGPT (optional)". Sign-in goes through the system browser (`ASWebAuthenticationSession`) and back to the app. The member chooses whether Huushold may use their ChatGPT plan, and can change that later in settings.
- **Identity stays separate.** The household's identity and data stay as decided in section 8 (iCloud in option B, Sign in with Apple in option A). ChatGPT is a *linked AI account*, not the login. That keeps the household working for a member without ChatGPT. In option A, if Sign in with ChatGPT is ever offered as a login, Sign in with Apple must be offered too (App Store rule 4.8).
- **Each request has a payer:**
  | Who asks | Payer |
  |---|---|
  | Member with a connected eligible plan (Go, Plus, Pro, Business) | Their ChatGPT plan |
  | Member without ChatGPT, or plan limit reached, or request not eligible | Huushold's allowance (the Huushold subscription) |
  | Background suggestions, memory extraction, recaps | On-device model first (free). If a stronger model is needed: the plan of a member who opted in to *"Also use my plan for background suggestions"*, on that member's own device. Otherwise Huushold's allowance. |
  | Shared household chat | The plan of whoever sent the message, falling back to Huushold's |
- **Background work on a member's plan, with conditions:**
  - *Check first:* whether OpenAI's plan-usage terms allow requests the user didn't start themselves (background jobs). If not, background work stays on Huushold's allowance.
  - *Separate opt-in:* off by default, because it uses up the member's own ChatGPT limits without them noticing.
  - *Runs on that member's device* (in option B background jobs already run on the device, `BGTaskScheduler`), with their token, preferably at night or while charging.
  - *Daily cap* (for example 10 background requests), so Huushold never eats the limit someone wants for ChatGPT itself.
  - *Fair attribution:* a shared job (the weekly recap) runs on whichever opted-in member's device gets there first, and is labelled with the plan it used. Area-specific suggestions prefer the area owner's plan.
  - Most of the signal engine is plain rules plus the on-device model anyway, so background usage stays small.
- **Transparency:** a small line under AI answers ("via your ChatGPT plan" / "via Huushold") and a usage view in settings, so nobody pays for the other without knowing.
- **Routing:** all AI requests go through the Huushold proxy, which adds either Huushold's API key or the member's ChatGPT access token (held in the device Keychain, sent per request, never stored on the server). One code path, one place for App Attest, limits and logging of usage counts. *Confirm against OpenAI's Sign in with ChatGPT docs whether plan-usage requests may pass through a proxy or must go directly from the device. If directly, the app calls OpenAI with the member's token and the proxy is used only for Huushold-paid requests.*
- **Not shared with Huushold:** connecting ChatGPT does not give Huushold the member's ChatGPT conversations or memories, and Huushold does not write into them. The household memory stays Huushold's (5.4).
- **Privacy:** Responses API with stored responses turned off (`store: false`). Conversation history and context stay in Huushold. Review OpenAI's data retention and zero-retention options before launch.

**Before and during the MVP**
- **Apply to OpenAI's Sign in with ChatGPT partner programme in Phase 0.** Plan usage in commercial apps needs OpenAI's approval. Without approval, the button can still link accounts (sign-in only), and everything runs on Huushold's allowance, so the MVP is not blocked.
- **Spike the iOS sign-in flow in week 1** on a physical iPhone (a callback problem on devices has been reported in OpenAI's developer forum).
- **Pricing:** the Huushold subscription includes a modest AI allowance. Households where both members connect ChatGPT need less of it, which could later justify a cheaper "Bring your ChatGPT" tier.

**The layers**
1. **Their AI comes to the app's data (MCP). This is the real "bring your own AI".** Each partner connects Huushold to *their own* Claude or ChatGPT. Their subscription pays for the conversation, and Huushold only serves data through MCP tools. Partners can use different assistants, because the board and the household memory live in Huushold, not in either AI. Claude and ChatGPT can also show interactive app views inside the chat (MCP Apps / ChatGPT Apps SDK), so a list or the board could appear right in the conversation.
   - Limit: this only works while someone is chatting. Background work (nudges, weekly agenda, memory extraction, recaps) can't run on their subscription.
2. **Built-in AI included in the Huushold subscription.** The app pays for API calls itself, for the features inside the app: brain-dump capture, breakdowns, check-in agenda, cleaning suggestions, background jobs. Costs per household stay small with a fast model, prompt caching and on-device AI for small jobs. Set a fair-use limit per household and a budget alert on the server.
3. **Optional (later): bring your own API key** (OpenAI or Anthropic) for power users who want heavier in-app use. Pay-as-you-go API billing, not a subscription. The key is stored encrypted on the server, and on a shared board the key owner chooses whether it is also used for shared jobs. Not for the average couple.

**Plus on-device AI** (Apple Foundation Models): free and private for small jobs, on devices that support it.

## 5.7 How the in-app AI creates tasks and ideas (agent loop on the device)

The app runs the AI "agent loop" itself. The model only *decides* which actions to take. The app *executes* them against its local data, so no server ever touches the household database (this fits option B, and works the same way in option A).

```
User: "Mom's 70th is in March, help us plan it"
  │
  ▼
iPhone app ── builds context: areas, members, related memories ("Mom loves gardening"),
  │           free weekends from EventKit, open tasks in Gifts
  │           + tool definitions
  ▼
Stateless proxy (App Attest, limits, payer) ──► OpenAI Responses API
  │   (member's ChatGPT plan via Sign in with ChatGPT, or Huushold's key)
  ◄── function_call: search_memory("Mom"), find_free_slots(weeks: 8)
app runs them locally, returns results ──► model
  ◄── function_call: create_task(...), create_list(...)  → shown as suggestion cards
  ◄── final text: short plan + 3 gift ideas
```

**Tools the app gives the model** (one Swift `ToolRegistry`, JSON schema per tool):
| Read | Write (proposed, then confirmed) |
|---|---|
| `list_tasks(filter)`, `get_task(id)` | `create_task(title, area, due?, load?, steps[])` |
| `search_memory(query)` | `update_task(id, …)`, `complete_task(id)` |
| `list_lists()`, `get_list(id)` | `create_list(title, items[], from_template?)`, `add_items` |
| `list_routines(due_only)` | `assign(id, member)`, `schedule_work_block(task, slot)` |
| `find_free_slots(range)` (EventKit) | `remember(fact)` (shown as a memory card) |
| `web_search` (the API's built-in web search tool, for ideas, prices, opening hours) | |

**Confirm, don't surprise**
- The model's write actions become **suggestion cards** ("Create 4 tasks for Mom's 70th?" with each task editable) instead of being applied silently. One tap applies all, and every applied batch can be undone.
- Small, safe actions inside the user's own scope (adding items to a list they asked about) can apply directly with an undo toast.
- Assigning anything to the *partner* always needs confirmation, and the partner sees "suggested by Anna via AI".

**Composing ideas**
- An **Ideas** mode for open questions: "What should we do this weekend?", "gift ideas for Mom under €80", "a cosy date night at home". The model combines household memory (likes, budgets, agreements), the calendar (free time) and web search (events, products).
- Answers come back as **idea cards**, each with one-tap actions: *Make it a task*, *Add to list*, *Save to memory*, *Not for us* (which also teaches the memory).
- **Proactive suggestions** when the app opens: the device notices upcoming things (a birthday in 3 weeks, a routine long overdue, a free Saturday) and shows at most one or two gentle suggestion cards a day, worded by the model.

**How the app knows what to compose**
The split: **simple rules decide *when*** to compose something, and **the model decides *what*** it says, using the context the app hands it.

1. **Trigger: why compose now?**
   - *Asked:* the user types or speaks a request, or taps a button in context ("Break it down" on a task, "Ideas" on a free Saturday).
   - *Noticed:* a deterministic **signal engine** on the device runs on app open and in background refresh. It looks for: a date from memory or the calendar coming up (birthday in 21 days, with no related task yet), a routine past due, a task stuck in Follow-up for a long time, a free weekend, check-in day, a just-completed task that usually has a follow-up ("Dentist done → book the next one in 6 months?"), a lopsided load. Each signal gets a score (urgency × importance × how long since we last suggested it). Only the top one or two become suggestions each day.
2. **Mode: what kind of answer?** The request or signal maps to a mode: *capture, plan, ideas, draft, rebalance, check-in*. The on-device model classifies free text. Each mode has its own **recipe**: instructions, the tools it may use, and the output format (task cards, idea cards, list, message draft).
3. **Context: what does it need to know?** The `ContextBuilder` collects only what's relevant:
   - entities mentioned or in the signal (Mom → her memories: likes gardening, turns 70, lives in Tampere)
   - the area and its owner, agreements (gift budget €80), and who is asking
   - time: free slots, deadlines, season
   - the **household profile** from setup (members, kids' ages, pets, home, city)
   - recent feedback ("not for us: escape rooms", ideas they liked before)
   The model can also pull more itself with read tools.
4. **Output: structured, not free text.** The model returns JSON that matches the mode's schema, and the app renders it as cards with one-tap actions.
5. **Learning from reactions.** Accepted, edited and dismissed cards are recorded. Dismissals with a reason become memories ("not for us: …"). Signal types that are often dismissed get a lower score, so suggestions get rarer and better.

**Two engines, same tools**
- Apple Foundation Models (on-device) also supports tool calling, so the *same* tool registry runs small jobs locally: splitting a quick note into list items, guessing an area, ticking items by voice.
- The OpenAI model (through the proxy, on the member's ChatGPT plan or Huushold's allowance) handles planning, ideas, drafting and web search. Claude can be added behind the same provider interface for Huushold-paid requests, since both use the same tool-call pattern.

**Swift building blocks:** `AIClient` (streaming SSE from the proxy), `ToolRegistry` (schemas ↔ Swift functions), `AgentLoop` (max ~8 steps, cancellable), `ContextBuilder` (picks the minimum data and shows "what was shared with the AI"), `PendingChanges` (suggestion cards, undo).

## 5.8 Embedded AI chat

**Where it lives**
- **Ask, a page in the tab bar** (also from the Action button / Siri, "Ask Huushold"): the general chat and every other chat. Tasks and lists have their own chat on their page, and a list's menu, the briefing and calendar events open a chat sheet over the screen you're on.
- **Household thread (shared):** one ongoing chat that *both partners and the AI* are in, like a group chat with a helpful third member. "@Huushold, what do we still need for the trip?" Either partner can pick up a conversation the other started. This is the shared "duet" experience inside the app.
- **Personal chats (private):** for things only you should see, for example planning your partner's surprise. Stored in your Personal zone.

**What a chat message can contain**
- Streaming text (Markdown rendered with `AttributedString` or MarkdownUI).
- **Inline cards:** suggested tasks, list previews, idea cards, a drafted message. Each has its buttons right in the chat (Apply, Edit, Add to list, Not for us). Applying one gives a small haptic and turns the card into "✓ Added 4 tasks".
- Mentions of board items (tap to open the task or list).
- Sources as links when web search was used.

**Input**
- Text, plus voice through dictation (on-device speech recognition).
- Quick-start chips that change with context: "What's due this week?", "Plan the weekend", "Split the cleaning", "Ideas for Mom's gift".
- Share sheet into the chat: a photo of a school notice or a PDF is read by the model (vision) and turned into tasks.

**How it works technically**
- SwiftUI chat view; messages in the local store and in CloudKit (household thread in the Household zone, personal chats in the Personal zone).
- Each turn runs the agent loop from 5.7: `ContextBuilder` rebuilds fresh context from the board *every turn* (current tasks, memories, calendar) instead of trusting old chat history, so the AI never works from a stale board.
- Long threads: keep the last ~20 messages verbatim and a rolling summary of older ones. Facts worth keeping become memory cards instead of living in chat history.
- Streaming through the stateless proxy (SSE). Stop button cancels the request. If offline, the on-device model answers simple questions about the local board, and the rest waits until the connection is back.
- In the shared thread, the AI reply is generated on the device of the person who asked and saved to the Household zone. The partner sees it after CloudKit sync, usually within a few seconds (push-triggered).
- Cost control: a fast model for quick questions, a stronger one for planning and ideas, prompt caching for the household context, a per-household monthly limit with a friendly notice.

**Tone and relationship safety**
- The assistant is on the *household's* side, never one partner's. If someone vents about their partner, it listens, stays neutral, suggests something practical (a handover, a check-in topic), and **never stores the venting as memory** or brings it up in the shared thread.
- In the shared thread it never reveals anything from personal chats or private memories.
- It suggests and drafts. It doesn't nag. Any change to the board still goes through the cards (5.7).

## 6. Making completion satisfying

Aim for "satisfying", not "addictive" or "competitive":

- **Physical completion moment.** A swipe or long-press to complete, with a short animation and sound (both can be turned off). Bigger tasks get a bigger moment.
- **"Weight lifted" meter.** Each completed task visibly removes its load weight from the board's "open load" gauge. Finishing should feel like the head getting lighter.
- **Shared streaks and rituals.** Count weekly check-ins held together, not tasks done per person.
- **Credit for invisible work.** Whoever *noticed* or *planned* the task gets credited on completion ("Noticed by Anna · Planned by Anna · Done by Mikko"). It shows the work behind the result.
- **Thank-you reactions.** One-tap "thanks ❤️" on a partner's completed task. Small, but it is the core emotional loop.
- **Monthly recap.** An AI-written summary: "This month you two handled 34 things, including X and Y. The 'Car' area moved to Mikko and it's running smoothly."
- **Area health.** Each area shows calm/green when nothing is overdue, a quieter signal than counting points.

Avoid: leaderboards between partners, point totals compared side by side, and guilt-based notifications.

## 7. Sharing & permissions

- Board roles: **Owner**, **Member**, **Viewer** (for example a grandparent who only sees the "Kids" area).
- Area-level visibility. Private tasks (for example a surprise gift for your partner) are hidden from selected members.
- Real-time sync: both partners see changes instantly.
- Invite by link or email.

## 8. Architecture

**Native iOS app first** (iPhone, then iPad, Apple Watch and Mac through the same SwiftUI code). The server is still needed: AI calls (the API key must never ship inside the app), the MCP server for Claude/ChatGPT, scheduled jobs (recurring tasks, nudges, recaps) and sync between partners.

```
┌──────────────────────────────┐   ┌───────────────────────┐
│ iOS app (SwiftUI)            │   │ External AI assistants│
│ SwiftData local store        │   │ Claude / ChatGPT      │
│ EventKit · App Intents/Siri  │   │ via MCP (OAuth)       │
│ WidgetKit · Live Activities  │   └──────────┬────────────┘
│ Share extension · Watch app  │              │
└──────────────┬───────────────┘              │
               │ sync (REST + realtime)       │
               ▼                              ▼
┌──────────────────────────────────────────────────────────┐
│                Domain API (TypeScript)                   │
│  boards · areas · tasks · lists · memory · activity      │
│  one service layer shared by: app API, realtime, MCP     │
└──────┬──────────────────┬──────────────────┬─────────────┘
       ▼                  ▼                  ▼
 ┌───────────┐    ┌───────────────┐   ┌───────────────────┐
 │ Postgres  │    │ Realtime +    │   │ AI orchestrator   │
 │ (+ RLS)   │    │ APNs push     │   │ Claude tool use   │
 └───────────┘    └───────────────┘   │ + scheduler       │
                                      └───────────────────┘
```

### 8.1 What going native gives

| iOS feature | What it does in Huushold |
|---|---|
| **Haptics + animation** (Core Haptics, SwiftUI) | The completion moment: a firm "thunk" and the load meter dropping. This is the biggest win for "satisfying". |
| **EventKit** | Two-way Apple Calendar sync from day one (5.5). |
| **App Intents / Siri / Shortcuts** | "Hey Siri, add coffee to groceries", "What's on our plate this week?", Action button. |
| **WidgetKit** (interactive) | Home and lock screen: tick grocery items, see "3 things today", without opening the app. |
| **Live Activities** | A shopping trip or packing session shows "18/30 packed" on the lock screen and Dynamic Island while both of you tick. |
| **Push (APNs)**, time-sensitive and location-based | Gentle nudges at the right moment: "You're near the pharmacy: Ella's prescription". |
| **Share extension** | Share a school email, a web page or a Notes checklist to Huushold, and the AI turns it into tasks or a list. |
| **Sign in with Apple** | One-tap sign-up, with a private relay email. |
| **Apple Watch** | Tick list items in the store, glance at today's things. |
| **On-device model** (Apple's Foundation Models framework, on Apple Intelligence devices) | Fast, private, offline small jobs: splitting a quick note into items, guessing the area. Bigger jobs (breakdowns, drafts, check-in agenda, memory) go to Claude through the server. |

### 8.2 Full tech stack

**iOS app**
| Need | Choice |
|---|---|
| Language & UI | Swift 6, SwiftUI, `@Observable`. Minimum iOS 17, with iOS 26 features (Foundation Models, newer widgets) where available. |
| Code structure | One Xcode project with local Swift packages: `Core` (models, domain rules), `Sync`, `AI`, `DesignSystem`, and one package per feature (Board, Lists, Check-in, Memory, Settings). Targets: app, widget extension, share extension, intents, and later watchOS. |
| Local store + offline sync | **PowerSync** (SQLite on the device, synced with Supabase Postgres, with an offline write queue) or SQLite/GRDB with your own sync. Don't write a sync engine yourself unless you have to. SwiftData is fine for local-only data but weak for two-way server sync. |
| Backend client | `supabase-swift` (auth, realtime, storage, edge function calls). |
| API contracts | OpenAPI spec for the non-CRUD endpoints (AI, memory, check-in), with `swift-openapi-generator` creating the Swift client, so app and server can't drift apart. |
| Apple frameworks | EventKit (calendar), AppIntents (Siri, Shortcuts, Action button), WidgetKit (interactive widgets), ActivityKit (Live Activities), UserNotifications, Core Location `CLMonitor` (place-based nudges), Core Haptics, AuthenticationServices (Sign in with Apple), StoreKit 2, FoundationModels (on-device AI), BackgroundTasks. |
| Animation | SwiftUI animations and `PhaseAnimator`/`KeyframeAnimator`, plus Core Haptics. Rive only if a designer makes animated illustrations. |
| Testing | Swift Testing (unit), XCUITest (main flows), `swift-snapshot-testing` (screens in light/dark and with large text). |
| Build & release | Xcode Cloud or GitHub Actions + fastlane. TestFlight for the pilot, then the App Store. |
| Crashes & analytics | Sentry (crashes, performance). TelemetryDeck or PostHog (privacy-friendly product analytics, feature flags). |

**Backend**
| Need | Choice |
|---|---|
| Platform | **Supabase**, hosted in an EU region (GDPR): Postgres, Auth (Sign in with Apple), Realtime, Storage, Edge Functions, `pg_cron`, `pgvector`, Vault for secrets. |
| Database | Postgres with row-level security as the main safety net for board sharing. Migrations with the Supabase CLI in git. Automated RLS tests ("Mikko can't read Anna's private tasks"). |
| Server code | TypeScript. Start with Supabase Edge Functions. When it grows, move to a small **Hono** service (Fly.io or Google Cloud Run, EU) for the domain API, AI orchestrator and MCP server. Zod for validation, Drizzle for typed queries. |
| Background jobs | `pg_cron` for simple timed jobs (recurrence, nudges). **Trigger.dev** or **Inngest** for longer AI jobs with retries (weekly agenda, monthly recap, memory extraction). |
| Push | APNs with token auth (`.p8` key) sent from the server: visible nudges plus silent pushes that trigger a sync. |
| Calendar feed | Edge function generating ICS (`ical-generator`) behind a secret, revocable URL. Google Calendar API later. |
| Email capture (later) | Postmark inbound or Cloudflare Email Workers: forward a school email to `home-xyz@in.huushold.app` and it becomes a task. |

**AI**
| Need | Choice |
|---|---|
| Model access | **OpenAI Responses API**, billed to the member's ChatGPT plan through Sign in with ChatGPT where possible, otherwise to Huushold's key, called from the server and streamed to the app. A fast model for capture, sorting and memory extraction, a stronger one for drafts, breakdowns and check-ins. Model names live in config. Anthropic API as an optional second provider for Huushold-paid requests. |
| Structure | Tool use and JSON-schema output for everything that changes data. The model proposes and the domain API validates and applies. |
| Cost & speed | Prompt caching for the household context (areas, members, memories) that repeats in every call. |
| Memory search | `pgvector` in the same Postgres, with OpenAI embeddings. |
| On device | Apple Foundation Models for quick private jobs, with the server as a fallback on devices without Apple Intelligence. |
| Quality | A small eval set (real, anonymised brain dumps → expected tasks) run in CI with promptfoo or a script. Guardrail check: no judgements about people in memories. |
| LLM observability | Langfuse (self-hostable in the EU) for traces, cost and failures, with personal data redacted. |

**External assistants**
| Need | Choice |
|---|---|
| MCP server | `@modelcontextprotocol/sdk` (TypeScript), Streamable HTTP, in the Hono service, calling the same domain layer as the app. |
| Auth for assistants | OAuth 2.1 with dynamic client registration, which Claude and ChatGPT connectors expect. Use Supabase Auth's OAuth server features if they cover it, otherwise a managed provider (WorkOS, Stytch or Auth0). Check this early, because it's the fiddliest part. |
| ChatGPT | ChatGPT apps/connectors are MCP-based, so the same server serves both. |

**Payments, security, operations**
| Need | Choice |
|---|---|
| Subscriptions | StoreKit 2 + **RevenueCat** (receipts, server-side entitlements via webhook to Supabase, Family Sharing). |
| Privacy & legal | GDPR: data processing agreements with Supabase, OpenAI and Sentry. In-app account deletion (an App Store requirement), data export, App Privacy labels, a clear note on what is sent to OpenAI. |
| Security | RLS everywhere, no API keys in the app, secrets in Supabase Vault or the host's secret store, Sign in with Apple and passkeys, point-in-time recovery backups. |
| Environments | dev / staging / prod Supabase projects, with preview branches for database changes. |
| Monitoring | Sentry (app + server), Supabase logs, uptime checks (Better Stack) on the API and MCP server. |

**Team to build it:** one iOS developer, one full-stack/backend developer who also owns the AI work, and a part-time designer, especially for the completion moments and the tone of the wording.

### 8.3 Option B: Apple as the backend (CloudKit), to decide

Now that the app is iOS-only, an all-Apple architecture is a real option.

| Piece | Apple-native choice |
|---|---|
| Accounts | The user's iCloud account. No sign-up, no passwords. |
| Data & sync | **CloudKit**, synced with **`CKSyncEngine`** (iOS 17+) into a local SQLite/SwiftData store. (SwiftData's built-in CloudKit sync doesn't support sharing between people, so use `CKSyncEngine`, or Core Data's `NSPersistentCloudKitContainer`, which does.) |
| Sharing the board | **`CKShare`** on a shared record zone: the partner is invited through Messages and accepts with their own Apple ID. Apple enforces who can read and write. |
| Sensitive fields | `encryptedValues` on CloudKit records: end-to-end encrypted with keys in the users' iCloud Keychain, so not even Apple can read memories, notes or health tasks. |
| Partner changes | `CKDatabaseSubscription` → silent push → sync. |
| Nudges & recurrence | Computed on the device: local notifications, `BGTaskScheduler` background tasks. |
| AI | Apple Foundation Models on the device for small jobs. For the OpenAI API (user's ChatGPT plan or Huushold's key): a **tiny stateless proxy** (for example a Cloudflare Worker) that only holds the API key, checks that requests come from the real app (App Attest), and stores nothing. Or the user's own API key in the Keychain. |
| Cost | Close to zero server cost. CloudKit data counts against the users' own iCloud storage (the board owner's, for the shared zone). |

**How the household shares data in option B**
- **Household zone (shared):** a custom record zone in the board creator's iCloud, shared with a zone-wide `CKShare`. It holds areas, tasks, lists, routines and the household memory. Partners read and write it through their `sharedCloudDatabase`. Encrypted fields stay end-to-end encrypted and readable by all participants.
- **Personal zone (not shared):** each member's own private zone for private tasks and memories (for example a surprise gift). Privacy then comes from *where the data is stored*, not from a flag that the app has to remember to check.
- **More members or limited access:** a share applies to a whole zone, so "grandma sees only the Kids area" needs its own zone (for example a "Kids" zone shared read-only with her).
- **Owner risk:** the zone lives in the creator's iCloud and uses their storage. If they leave or stop sharing, the others lose access, and CloudKit can't transfer ownership. Mitigation: every device keeps a full local copy, and the app offers "Take over household", which copies the data into a new zone owned by the remaining partner.
- **Same item edited at the same time:** `CKSyncEngine` reports the conflict, and the app merges field by field against the last version both saw. If both changed the same field, the newer edit wins, a notice says so, and History keeps the other version for restoring.

**Where each kind of entry lives (option B)**
| Entry | Source of truth | Copies elsewhere |
|---|---|---|
| Tasks, areas, routines, household memory, shared lists | Huushold's CloudKit container, in the shared Household zone (in the creator's iCloud) | Local SQLite copy in the app's sandbox on every member's device (iOS data protection) |
| Private tasks and memories | Huushold's CloudKit container, in the member's own Personal zone | Local copy on that member's devices only |
| Calendar events | Huushold: the task's time is the source of truth | Written via EventKit into each member's **own** calendar (iCloud, Google or Exchange, whichever account the chosen calendar belongs to). Optionally into a shared iCloud calendar the couple already has, chosen in settings. Huushold keeps the event's `calendarItemExternalIdentifier` in the member's Personal zone to update it later. |
| Apple Reminders | Not used by default. With the optional mirror on: written via EventKit into a list in the member's Reminders, and Huushold stays the source of truth | |
| Apple Notes | Never stored there (no API). Notes is only an import source (paste / share sheet) | |

**How Claude/ChatGPT read the data in option B**
1. **In-app AI (any device):** the app reads the local copy and sends only what one request needs, through the stateless proxy (or the user's own key). Claude sees that one request, and nothing is stored.
2. **Mac app with a local MCP server:** the Mac app has the same synced data and exposes MCP tools on the machine. Claude Desktop connects to it directly. (ChatGPT's connectors generally expect a remote server, so check before promising ChatGPT on Mac.)
3. **iPhone via Shortcuts:** Huushold exposes App Intents ("Get this week's tasks", "Add to list"). A Shortcut can pass that to an AI model action (iOS 26 Shortcuts can call Apple's models or ChatGPT) and write the answer back with another intent. It works on the phone with the user's own ChatGPT, but you set it up yourself.
4. **Share sheet:** "Share board summary" sends a text snapshot to the Claude or ChatGPT app. Manual and read-only, but it works today with no setup.
5. **Opt-in cloud bridge (hybrid):** a member turns on "Connect Claude/ChatGPT", and the app mirrors *selected* household data (no end-to-end-encrypted fields unless allowed) to a small server that hosts a remote MCP server. Changes the assistant makes are queued on the server and applied to CloudKit by the app the next time it syncs (triggered by a push). A server can't write to users' private CloudKit data itself. **Both partners must agree**, because it is shared household data.
- Not recommended: CloudKit Web Services with a user's web auth token stored on a server. It is possible but fragile, and works against the privacy reasons for choosing B.

**What Apple then handles:** authentication, access control for the shared board, encryption in transit and at rest, end-to-end encryption for marked fields, backups, scaling. Fewer GDPR processors.

**What you still handle:** what is sent to Claude (data minimisation), security of the AI proxy, data on the device, and the schema (CloudKit production schemas can only grow, so plan fields carefully).

**What gets harder or is lost**
- **Claude/ChatGPT through MCP from the phone (the biggest loss).** A server can't read users' CloudKit data in the background, so a cloud MCP server isn't possible. Workaround: a **Mac app that runs a local MCP server**, which Claude Desktop can connect to. ChatGPT and Claude on the iPhone could not reach the board.
- **Background AI** (weekly agenda prepared in advance, memory extraction, monthly recap) runs only when someone opens the app, not on a server schedule.
- **Never web or Android:** CloudKit JS exists but is awkward. Choosing CloudKit locks the app to Apple.
- **Harder debugging and support:** no admin database to look at. Sync conflicts must be handled in the app.
- Both partners need iCloud turned on, with storage space.

**Comparison**
| | Supabase (option A) | CloudKit (option B) |
|---|---|---|
| Privacy story | Good (EU hosting, RLS) | Excellent (Apple, end-to-end fields) |
| Running cost | Grows with users | Close to zero |
| Claude/ChatGPT connection | Full, from any device | Mac only (local MCP) |
| Background AI jobs | Yes | Only on the device |
| Web/Android later | Easy | Practically closed |
| Build effort | Medium | Medium (sync and sharing are fiddly) |

**Recommendation:** If the Claude/ChatGPT connection from any device is central to the product, choose A. If privacy and simplicity matter most and MCP can be Mac-only for now, choose B. A hybrid (CloudKit plus an *opt-in* cloud copy just for the MCP connection) is possible later, but gives up much of B's simplicity.

### 8.4 Tech stack for option B (CloudKit) with in-app agent and chat

Choosing CloudKit, running the AI agent on the device, and adding chat moves almost everything *into the app*. The server shrinks to one small AI proxy.

**iOS app (this is now the product)**
| Need | Choice |
|---|---|
| Language & UI | Swift 6, SwiftUI, `@Observable`. Minimum iOS 17 (needed for `CKSyncEngine`). iOS 26 extras where available (Foundation Models, new speech APIs). |
| Local store | SQLite with **GRDB**: full control over the record ↔ CloudKit mapping, fast queries and observation for SwiftUI. (SwiftData's own CloudKit sync can't share between people, and mapping it to `CKSyncEngine` by hand is awkward.) |
| Sync & sharing | **`CKSyncEngine`** for the Household and Personal zones. **`CKShare`** for the zone-wide household share, invited with SwiftUI `ShareLink` / `UICloudSharingController`. `encryptedValues` for memories, notes, chats, health. |
| Partner updates | CloudKit database subscriptions → silent push → `CKSyncEngine` fetch. No own push server. |
| Notifications & background | Local notifications (`UserNotifications`), place-based nudges (`CLMonitor`), `BGTaskScheduler` for the signal engine and recurring routines. |
| AI core (own Swift package) | `AIClient` (streaming SSE with `URLSession.bytes`, OpenAI Responses API format, each request tagged with its payer), `ToolRegistry` (function-calling schemas), `AgentLoop`, `ContextBuilder`, `SignalEngine`, `PendingChanges` (cards + undo). |
| ChatGPT account | **Sign in with ChatGPT** via `ASWebAuthenticationSession`. Access and refresh tokens in the Keychain (per member, per device). Plan-usage consent and a usage view in settings. |
| On-device AI | **Foundation Models** (with its tool calling) for small jobs and offline answers. Memory search with on-device embeddings (`NLContextualEmbedding`) over a few hundred memories, no vector database needed. |
| Chat | SwiftUI chat view, **MarkdownUI** (or `AttributedString` Markdown) for rendering, inline card views. Messages stored as CloudKit records (encrypted). |
| Voice & documents | Speech framework (on-device dictation), **VisionKit** document scanner and `PhotosPicker` for school notices, sent to Claude's vision through the proxy. |
| Apple integrations | EventKit, AppIntents (Siri, Shortcuts, Action button), WidgetKit, ActivityKit, Core Haptics, Sign in with Apple *not needed* (the iCloud account is the identity). |
| Security | **App Attest** (DeviceCheck) so only the real app can use the proxy. Keychain for ChatGPT tokens and an optional own API key. |
| Payments | StoreKit 2. Signed transactions are checked by the proxy for the household's AI allowance. RevenueCat is optional. |
| Quality | Swift Testing, XCUITest, snapshot tests. A sync test plan with two test iCloud accounts on two devices (sharing, conflicts, "take over household"). |
| Release & monitoring | Xcode Cloud or GitHub Actions + fastlane, TestFlight. Sentry for crashes. TelemetryDeck for privacy-friendly analytics. |
| CloudKit operations | Development and production environments. Schema deployed with CloudKit Console / `cktool`, *only additive changes in production*, so the schema is planned and reviewed like an API. |

**Server: only the AI proxy**
| Need | Choice |
|---|---|
| Runtime | **Cloudflare Workers** (TypeScript), a few hundred lines. Stateless. |
| What it does | Checks App Attest. Decides the payer: with a member's ChatGPT token it forwards on their plan, otherwise it checks the StoreKit entitlement and Huushold's per-household limits and uses Huushold's key. Picks the model, forwards to the **OpenAI Responses API** with streaming (function calling, web search, vision), streams the answer back, and falls back to Huushold's allowance when a plan limit is hit. |
| What it never does | Store or log message content. Only counts tokens, latency and errors. |
| Limits state | Durable Objects (or KV) per household for budgets, in the EU jurisdiction. |
| Secrets | Huushold's OpenAI API key (and later an optional Anthropic key) and the Sign in with ChatGPT client credentials, in Workers secrets. ChatGPT user tokens are never stored on the server. |
| AI quality | An eval suite of anonymised example households and requests, run against the proxy in CI (promptfoo or a script). |

**Later, only if wanted**
- **Mac app** from the same SwiftUI code, with a local MCP server (official MCP Swift SDK) for Claude Desktop.
- **Opt-in cloud bridge** for Claude/ChatGPT on the phone: a small Postgres (Supabase) plus a remote MCP server (TypeScript SDK) with OAuth, holding only the data both partners agreed to share.

**What drops out compared with option A (8.2):** Supabase, row-level security, the Hono service, Trigger.dev/Inngest, the APNs sender, pgvector and Voyage, server-side Langfuse traces, and the cloud MCP server (moved to "later").

**What gets bigger:** the iOS app. Sync, sharing, conflicts, the agent loop, chat and the signal engine all live in it. **Team:** two iOS developers (one owning sync and data, one owning AI and chat), the proxy as a side task for one of them, and a part-time designer.

### Data model (first cut)
```
users(id, name, email, settings)
boards(id, name, created_by)
board_members(board_id, user_id, role)
areas(id, board_id, name, owner_id, visibility)
tasks(id, board_id, area_id, title, notes, status, load, due_at,
      starts_at?, ends_at?, location?, calendar_kind[none|deadline|event|work_block],
      recurrence_rule, parent_task_id, private_from[], created_via)
task_phases(task_id, phase[notice|plan|do|follow_up], owner_id, done_at)
activity(id, board_id, actor_id, via[app|ai|mcp:chatgpt|mcp:claude], action, payload, at)
reactions(activity_id, user_id, kind)
lists(id, board_id, area_id?, task_id?, title, is_template, pinned, checked_to_bottom, visibility)
list_items(id, list_id, parent_item_id?, text, is_heading, checked, checked_by?, checked_at?,
           mention_user_id?, position /* fractional index */, promoted_task_id?, deleted_at?)
rooms(id, board_id, name, icon)
routines(id, board_id, area_id?, title, room_ids[], interval_days, flex_days, effort[quick|normal|big],
         assign_mode[fixed|alternate|rotate|anyone], owner_id?, next_owner_id?, paused_until?,
         last_done_at?, last_done_by?)
routine_logs(id, routine_id, user_id, done_at, minutes?, session_id?)
cleaning_sessions(id, board_id, started_at, ended_at?, participants[])
calendar_links(user_id, provider[ics|eventkit|google], scope[mine|household], token_hash, external_calendar_id?)
external_events(task_id, link_id, external_id, etag, synced_at)
ai_threads(id, board_id, task_id?, messages jsonb)
```

Lists as rows: list items are stored one per row, ordered by a fractional index, and synced live. This is simpler than a collaborative text editor (CRDT), and the AI and MCP can read and write items directly. A CRDT such as Yjs is worth it only if lists grow into free-form rich notes.

## 9. Roadmap

**Phase 0: Validate (1–2 weeks)**
- Interview 8–10 couples or households, focusing on the person carrying the load *and* the partner.
- Prototype only the MCP server + a minimal board, used from Claude/ChatGPT. Check whether talking to an AI really lowers the effort of capturing tasks.
- **Apply to OpenAI's Sign in with ChatGPT partner programme** (plan usage needs approval).
- Spike: Sign in with ChatGPT on a physical iPhone, plus one Responses API call with the member's token through the proxy.

**Phase 1: MVP (8–10 weeks, iOS)**
- SwiftUI app, Sign in with Apple, offline-first SwiftData store with sync.
- Boards, areas, tasks, 2-person sharing (invite by link), realtime.
- In-app AI: brain-dump capture, breakdown, drafting, on the OpenAI Responses API.
- **Sign in with ChatGPT:** optional connect in onboarding, plan-usage consent, payer routing with fallback to Huushold's allowance, "via your ChatGPT plan / via Huushold" labels, usage view.
- Shared lists: checklists, live editing, templates, lists attached to tasks.
- MCP server with core tools.
- Completion moment with haptics, thank-you reactions, weight-lifted meter.
- Apple Calendar through EventKit: appointments, deadlines, weekly check-in.
- Push notifications. Share extension.
- TestFlight pilot with the interviewed couples.

**Phase 2: Habit (4 weeks)**
- Weekly check-in ritual, recurrence, nudges, monthly recap.
- Lifecycle phases and invisible-work credit.
- Area handover.
- Siri / App Intents, interactive widgets, Live Activities for lists.
- Shared household memory.
- Household cleaning: rooms, routines, freshness, cleaning sessions with a Live Activity.

**Phase 3: Breadth**
- Apple Watch app, iPad and Mac (same SwiftUI code). Optional Reminders mirror.
- Reading calendars for free slots (opt-in). Google Calendar sync. ICS feed for other calendars.
- Email/forward capture.
- More than 2 members (siblings caring for parents), viewer role.
- Templates ("New baby", "Moving house", "Yearly home maintenance").

## 10. Risks & open questions

- **Turning into another chore.** If maintaining the app is itself meta work, it fails. Capture must be near-zero effort, which is why AI and external assistants matter.
- **Relationship dynamics.** Balance data can start fights. Keep the tone neutral, avoid comparisons, and test the wording carefully.
- **iPhone-only household (decided: iOS only for now).** Native iOS shuts out a partner who uses Android, and the whole idea depends on *both* people being in. Mitigation: a light web companion (lists, tasks, ticking off) on the same backend, or an invite that works in the browser. Decide after the interviews how common mixed households are in the target group.
- **App Store review and costs.** An Apple Developer account (99 USD a year), and review time for every release. AI features need a clear privacy label and a note on what goes to OpenAI.
- **Privacy.** Household data is sensitive. Encrypt it, never train on it, offer clear export and delete, and send only the data a task needs to the LLM.
- **External assistant integration.** Confirm what "ChatGPT DOT" and "Claude Duet" actually expose. Does a shared or multiplayer assistant session map to a *board*, so both partners talk to the same AI about the same board?
- **Dependence on OpenAI's approval and policy.** Plan usage needs partner approval, and the terms, eligible plans and limits can change. Mitigation: the payer abstraction, with Huushold's allowance always available as a fallback, and the provider interface kept open for Claude.
- **Fairness of who pays.** In a mixed household, one partner's plan may carry most of the shared AI use. Show the payer on every answer and let each member turn plan usage off.
- **Open question:** Should the "load" estimate be visible to both partners by default, or opt-in?
- **Open question:** Monetisation: a per-board subscription (the whole household pays once) seems to fit the sharing concept.

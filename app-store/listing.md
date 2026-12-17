# Clouded: App Store listing

Copy each block into App Store Connect. Limits are Apple's character limits.

## App information

**Name** (30)

```text name
Clouded
```

**Subtitle** (30)

```text subtitle
Tasks, calendar and focus
```

- **Primary category:** Productivity
- **Content rights:** Does not contain, show or access third-party content
- **Price:** Free
- **Copyright:** 2026 Dylan Mares (check that this matches the name on your Apple Developer account)

## Version page

The version number has to match the build: **2.0**.

**Promotional text** (170, can be changed any time without a review)

```text promo
See your tasks, events and free time in one list. Type "Call mom Friday 3pm" and the due date is set for you.
```

**Description** (4000)

```text description
Clouded puts your tasks, calendar and focus time in one calm place, and on your Lock Screen, so you can see what's next without opening anything.

YOUR DAY IN ONE LIST
Connect your calendar and Today shows your events, your tasks and the free time between them. Tap a free slot to plan a task there, or add a new event.

ADD TASKS THE WAY YOU'D SAY THEM
Type "Call mom Friday 3pm" and Clouded sets the due date and time. Tasks can repeat, belong to a color-coded category, and remind you when they're due.

CLEAR YOUR HEAD
Tap the mic and talk. Brain Dump turns each sentence into an item, and you can add them all as tasks in one tap.

GOALS YOU CAN SEE MOVING
Give a goal a target date and break it into steps. Each step you check off fills the progress bar.

FOCUS
Start a focus timer, pick the task you're working on, and follow the countdown on your Lock Screen. Clouded adds up your focus minutes each month.

WIDGETS AND SIRI
Put today's tasks, your next event, your goals or your progress on the Home Screen or Lock Screen. Ask Siri to add a task, save a brain dump or start a focus session.

NOTES AND PROJECTS
Keep quick notes, and give bigger efforts their own task list.

SYNCS THROUGH YOUR ICLOUD
Your items stay in step across your devices through your own iCloud account. There is no Clouded account to create, and there are no ads.

CONNECT YOUR AI AGENT (OPTIONAL)
If you use an AI agent that supports custom connectors, you can let it read your Clouded items and help you plan: break a goal into dated steps, add tasks and check on your progress. This is off until you turn it on. While it's on, an encrypted copy of your items and upcoming events is kept on Clouded's server so your agent can reach them. You can make it read-only, remove an agent, or turn it off and erase the copy at any time.
```

**Keywords** (100)

```text keywords
todo,planner,reminders,goals,timer,widget,notes,checklist,to-do,schedule,pomodoro,brain dump,list
```

- **Support URL:** `https://github.com/dmares06/clouded/issues` works today. A support page on your site would be better for people without a GitHub account.
- **Privacy Policy URL:** `https://clouded.dylanmares06.workers.dev/privacy`
- **Marketing URL:** leave empty. The site only describes the Mac app.

## Screenshots

Upload these to the **iPhone 6.9" Display** slot, in this order. Apple scales them for smaller iPhones.

1. `screenshots/1-today.png`: tasks, events and free time
2. `screenshots/2-quick-capture.png`: a typed date becoming a due date
3. `screenshots/3-goal.png`: a goal with its steps
4. `screenshots/4-tasks.png`: the task list
5. `screenshots/5-focus.png`: the focus timer

## App Privacy answers

**Do you or your third-party partners collect data from this app?** Yes.

The only reason is the optional AI agent feature, which keeps a copy of the person's items on Clouded's server. Apple counts that as collecting, even though it's optional and encrypted.

| Question | Answer |
|---|---|
| Data type | **User Content → Other User Content** (tasks, goals, projects, notes, brain dumps, calendar events, monthly totals) |
| Used for | **App Functionality** only |
| Linked to the person's identity? | **Yes.** There's no account or name, but the copy belongs to one person's connection and their notes can contain personal details, so this is the careful answer |
| Used for tracking? | **No** |

Leave every other data type unticked:

- **iCloud sync:** items go to the person's own private iCloud, which you can't read.
- **Contacts, location, purchases, diagnostics, advertising:** the app doesn't use any of them.
- **Audio:** dictation goes to Apple's speech recognition. Clouded doesn't keep the recording or send it to its server.

## Age rating

Answer **No** or **None** to every question. This should give the lowest rating, 4+. The app has no chat, web browsing, shared content, purchases or ads. The AI agent is a separate product that the person connects, not a chatbot inside Clouded.

## App Review information

- **Sign-in required:** No
- **Contact name, phone and email:** fill in your own.

**Notes** (4000)

```text review
Clouded is a personal planner. It has no account and no sign-in. All features are free.

PERMISSIONS
- Calendar: shows upcoming events on the Today tab and in widgets, and saves events the person creates with "Add event".
- Microphone and Speech Recognition: used only while the person dictates a task or brain dump.
- Notifications: reminders for tasks with a due date.

SYNC
Items sync through the person's private iCloud database. The app also works without an iCloud account.

OPTIONAL AI AGENT CONNECTION
Tap the cloud icon at the top of any tab, then "Connect an AI Agent". The screen explains what an agent can read and that an encrypted copy is stored on our server. Nothing is sent until the person taps "Turn On Agent Access". The person then adds the server address shown to their own AI agent (one that supports remote MCP servers) and types the one-time code from the app. The app itself contains no chatbot and generates no AI content. "Turn Off Agent Access" on the same screen erases the copy from our server.
```

## Unlisted app request

Submit the app for review first, then send Apple's form: https://developer.apple.com/contact/request/unlisted-app/

```text unlisted
Clouded is a finished personal planner made for a small, known group of people: my family. I would like to share it by direct link instead of listing it publicly, because it isn't meant for a general audience and I don't plan to market it. Everyone who uses it will get the link from me.
```

If Apple says no, release it as a normal public app. That doesn't expire either.

## Fix before submitting

**Done, waiting to be merged**

- **Privacy manifest:** the app and the widgets each have a `PrivacyInfo.xcprivacy`. It matches the App Privacy answers above.
- **Privacy policy:** now covers the iPhone app, iCloud sync and Apple's speech recognition.
- **Dead support email:** removed from the site. Until there's a new address, the site links to the GitHub issues page. To switch, change `landing/lib/support.ts` and the Support URL above.

- **Agent server:** runs on Cloudflare Workers with a D1 database at `https://clouded.dylanmares06.workers.dev`, and passed a full sign-in test. The app points at this address.

**Still to do**

1. **Deploy the iCloud schema to Production** for `iCloud.com.kimberlymares.Cloud` at icloud.developer.apple.com, or sync fails for everyone who installs from TestFlight or the App Store.

**Later, optional**

- **Own domain and support email.** Register a domain (for example `getclouded.app`) in Cloudflare, add it to the `clouded` Worker as a custom domain, and forward a support address to your Gmail with Email Routing. Then update `CloudedConfig.agentServerURL`, `landing/lib/support.ts` and the URLs above. Keep the `workers.dev` address working, because builds already installed still use it.

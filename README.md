# Stint

A focus timer that lives in the Mac menu bar. It counts your focus sessions and breaks, rings when time is up, and waits for you to decide what comes next. Every session is saved, so you can see where your time went.

<p align="center">
  <img src="Images/panel-light.jpg" width="320" alt="The timer under the menu bar in light mode, with 17:24 left to focus">
  <img src="Images/panel-dark.jpg" width="320" alt="The same timer in dark mode">
</p>

The sessions in these photos are made up.

## What it does

- Rings when time is up, then keeps counting until you decide. Nothing switches by itself.
- Counts without a time limit when you don't know how long something will take, and logs it when you stop.
- Saves every session, with statistics by day, week, month and year.
- Shows today against your goal, with a colour for each category.
- Blocks apps, and websites in Safari, Chrome and other browsers, while you focus.
- Works with Apple Calendar, Shortcuts, Siri, Spotlight, widgets, Control Center and Focus filters.
- Updates your Slack status, if you want.
- Syncs finished sessions between your Macs through iCloud Drive.
- Exports your history.
- Stays small: 3.6 MB on disk, and about 0.01% CPU while it waits in the menu bar.

It has no account, no ads and no tracking.

## Installing it

You need a Mac with Apple silicon and macOS 27.3 or later.

1. Download the `.dmg` file from the [latest release](https://github.com/irohit0001/stint/releases/latest) and open it.
2. Drag **Stint** onto the Applications folder in the window that appears. Then eject the disk and open Stint from Applications.
3. macOS says it can't check the app. Close that message, go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.

You do step 3 only once. macOS asks because Apple hasn't notarized the app, which takes a paid developer account. If you'd rather not, [build it yourself](#building-it).

## Every day

1. Click the timer in the menu bar and press **Start Focus**. Type what you're working on, if you like.
2. When time is up, Stint rings and a small popup appears under the menu bar. The session keeps counting until you choose:
   - **Start Break** logs the session and starts the break.
   - **Keep Going** shrinks the popup to the running time. Click it when you're done.
   - **Stop** logs the session and starts nothing. Your break is lined up, and **Start Break** in the timer begins it when you're ready.
   While the timer runs, a click on it shows a small card with pause and stop. Click the time on it for the rest.

   <img src="Images/card.jpg" width="320" alt="A small dark card with pause, stop and the time left">

3. A break ends the same way. It rings and keeps counting until you press **Start Focus**, **Keep Resting** or **Stop**.

| Time is up | You keep going | The break is over |
| --- | --- | --- |
| <img src="Images/time-is-up.jpg" width="270" alt="A popup says focus time is up, with Start Break, Keep Going and Stop"> | <img src="Images/still-going.jpg" width="270" alt="A small popup shows the time you've run over"> | <img src="Images/break-over.jpg" width="270" alt="A popup says the break is over, with Start Focus, Keep Resting and Stop"> |

Nothing ends or switches by itself. If you'd rather have that, turn on "Start breaks without asking" in Settings > Timer.

Good to know:

- **Don't know how long it will take?** Press **∞** beside the start button and pick Focus or Break. It counts until you stop it, never rings, and is logged like the rest. For breaks, that's also ⇧⌘B, or for all of them in Settings > Timer.
- **Different length, just this once:** drag the dot on the ring.
- **Different lengths for good:** Settings > Timer. You can keep several sets, such as 25/5 and 50/10.
- **Right-click** the menu bar timer for quick actions.
- **⌘1 to ⌘5** switch between Timer, Day, History, Statistics, and Goal & Categories.
- **Popup in the way?** Drag it somewhere else.
- **Do Not Disturb doesn't silence it.** The ring and the popup are Stint's own, not a notification.
- **If you don't answer,** it rings for up to a minute, then again every 5 minutes. After three reminders that nobody hears, it stays quiet.
- **Away from the Mac:** sleeping or locking it pauses focus. When you're back, **Resume** leaves the time away out and **I Was Working** counts it. Once time is up, time away never counts. Breaks keep counting.
- **Gone for longer than 10 minutes?** If you end the session as soon as you're back, it's logged as ending when you left.
- **Didn't start the break you lined up?** Once it would have been over, Stint goes back to focus.
- **During a break Stint keeps the Mac awake** so it can ring. The screen still turns off. It can't ring with the lid closed.
- **Forgot to end a break?** One that runs more than 3 hours over is logged at its planned length.
- Sessions shorter than a minute aren't saved.

## Where your time went

**Timer** shows today against your goal, one colour per category. Click the bar for the log, by category or in order.

<img src="Images/log.jpg" width="820" alt="The log of a day, with the time and the sessions of each category">

**Goal & Categories** is where you set the daily goal, pick your durations and arrange your categories.

<img src="Images/goals.jpg" width="820" alt="The daily goal, the durations with the selected one ticked, and the categories">

**Statistics** shows a day, week, month or year, by category and by time of day.

<img src="Images/statistics.jpg" width="820" alt="Statistics for a month: focus time, sessions, streak, a bar for each day, categories and time of day">

**Day** puts your sessions beside your calendar. A long pause shows as a gap.

<img src="Images/day.jpg" width="820" alt="A day with focus sessions on the left and calendar events on the right">

**History** lists every session, with its note and how it went.

<img src="Images/history.jpg" width="820" alt="A list of sessions grouped by day">

## Where to find things

| What you want | Where it is |
| --- | --- |
| Open Stint when you log in | Settings > General |
| Show the ring, minutes or seconds in the menu bar | Settings > General |
| Daily goal | Goal & Categories |
| Which durations are in use | Goal & Categories, or the title above the ring |
| Lengths, breaks with no time limit, starting without asking, extra time, pausing when you're away | Settings > Timer |
| Commitment mode (no pausing, skipping or quitting) | Settings > Timer |
| The ring and its volume, full-screen breaks, rain or ticking while you work | Settings > Alerts & Sound |
| Block apps and websites during focus | Settings > Blocking |
| Categories, each with its own lengths if you want | Goal & Categories |
| Save sessions to Apple Calendar | Settings > Calendar |
| Do Not Disturb during focus, your own shortcuts and scripts | Settings > Automation |
| Slack status | Settings > Slack |
| Keyboard shortcuts that work in any app | Settings > Keyboard |
| Sync through iCloud Drive, export, restore, delete | Settings > Data & Sync |
| Add a session or break you didn't time | History, the + button |
| Change or delete a session | History, double-click or right-click it |
| Change or delete a break | Day, click or right-click it |
| Widgets | Right-click the desktop > Edit Widgets > Stint |
| Control Center switch | Control Center > Edit Controls > Stint |
| Change the timer with a Mac Focus mode | System Settings > Focus > pick a Focus > Add Filter > Stint |

## What macOS will ask you

Each question appears only when you use the feature that needs it.

- **Calendar:** when you press Connect in Settings > Calendar.
- **Control of Safari, Chrome and other browsers:** once per browser, for website blocking. Stint reads the address of the tab in front, only during focus, and doesn't keep it.

## Shortcuts, Siri and links

Stint adds these actions to the Shortcuts app, Siri and Spotlight: Start Focus, Start Break, Pause, Resume, Stop, Skip, Add Time, Get Timer, Get Focus Time and Log Focus Session.

Links work from Raycast, Alfred, the Terminal or a web page:

```
stint://start?minutes=50&title=Write&category=Work
stint://break?minutes=10
stint://break?minutes=0      (no time limit)
stint://pause   stint://resume   stint://toggle
stint://skip    stint://stop     stint://extend?minutes=5
stint://show/statistics
```

Scripts go in the folder that Settings > Automation opens. Name each one after its moment: `focus-start`, `focus-end`, `break-start`, `break-end`, `pause`, `resume` or `stop`, ending in `.sh`, `.scpt` or `.applescript`. A script receives the title, the category and the length in minutes, which is 0 with no time limit.

## Your data

Everything stays on this Mac unless you turn on sync, Slack or a calendar.

- History: `~/Library/Application Support/Stint/History.sqlite`
- Settings: `~/Library/Preferences/app.stint.mac.plist`
- Slack token, if you add one: your keychain

To back up, use Settings > Data & Sync > Export > Backup, or pick a sync folder. Each Mac writes its own file there and only reads the others, so two Macs can't overwrite each other.

Restoring a backup brings back what's missing, including sessions you deleted since. It never replaces a session with an older version.

## What it uses

Measured on an Apple M1 with macOS 27.3 and the timer running. The app takes 3.6 MB on disk.

| State | CPU | Memory |
| --- | --- | --- |
| Menu bar only, ring or minutes | about 0.02% | 10 to 13 MB |
| Menu bar only, showing seconds | 2 to 3% | 11 to 13 MB |
| Time is up and it rings | 9% for a few seconds, then about 1.3% | 17 MB |
| Popup with the running time | under 1% | 17 MB |
| Timer window in view | about 0.5% | 37 MB |
| After closing all windows | about 0.02% | 40 to 60 MB |

Seconds cost more because macOS redraws the menu bar every time an item in it changes. That's why Stint shows minutes unless you choose otherwise.

The memory left after closing windows is macOS's own window drawing code, which stays loaded once an app has used it. It doesn't grow with use. Quitting and reopening Stint brings it back down.

## Limits

- The running timer isn't shared between devices, and there is no iPhone or Apple Watch app. Finished sessions do sync between Macs.
- Firefox gives other apps no way to read or change its tabs, so its sites can't be blocked. You can block the whole app.
- It needs macOS 27.3 and an Apple silicon Mac.

## Building it

Open `Stint.xcodeproj` in Xcode 27.3 and press ⌘R. ⌘U runs the tests. Or in the Terminal:

```bash
xcodebuild -project Stint.xcodeproj -scheme Stint -configuration Release -derivedDataPath build build
```

The app ends up in `build/Build/Products/Release/Stint.app`. Quit Stint before you replace the copy in `/Applications`.

This needs no Apple account: the app is then signed for your Mac only. To sign with your own team, copy `Config/Signing.example.xcconfig` to `Config/Signing.xcconfig` and put in your team ID. Git ignores that file.

To make the disk image for a release, run `Tools/make-dmg.sh`. It builds the last commit from a clean copy, without your signing team, stops if it finds your name, email or home folder in the app, and puts `Stint-<version>.dmg` in `build`.

The photos above are taken by the app itself, from a debug build and with sample sessions:

```bash
open -n -g path/to/debug/Stint.app --args -dataDirectory /tmp/stint-data -snapshots /tmp/stint-photos -only readme,light
```

| Folder | What's in it |
| --- | --- |
| `Core` | The timer, history, statistics and settings. No interface, and covered by tests. |
| `Stint` | The app: menu bar, windows, settings and everything that talks to macOS. |
| `StintWidgets` | The widgets and the Control Center switch. |
| `Shared` | The few things both of them need. |
| `StintTests` | The tests. |
| `Tools` | The script that makes the disk image, and the picture in its window. |
| `Config` | Version number, build settings and signing. |
| `Images` | The photos in this file. |

## License

[MIT](LICENSE). You can use, change and share it, as long as you keep the copyright notice.

<div align="center">
  <h1>Opalo: Skydive</h1>
  <p><strong>Control your iPhone by voice, across apps. An unofficial mobile Skydive client for iOS.</strong></p>
  <a href="https://hemal08ce094.github.io/opalo-skydive/"><img src="site/assets/social.png" width="860" alt="Opalo: Skydive, a mobile Skydive client for iPhone. Talk to your iPhone. It taps."></a>
  <br><br>
  <a href="https://testflight.apple.com/join/hw1AKsqD"><strong>Join the TestFlight beta</strong></a> &nbsp; · &nbsp;
  <a href="https://hemal08ce094.github.io/opalo-skydive/">Website</a> &nbsp; · &nbsp;
  <a href="#first-session">First session</a> &nbsp; · &nbsp;
  <a href="#build-for-iphone">Build for iPhone</a> &nbsp; · &nbsp;
  <a href="#privacy-and-control">Privacy</a> &nbsp; · &nbsp;
  <a href="#questions">Questions</a>
</div>

<br>

Opalo is a voice agent for iPhone. Say what you want done, and it opens apps, taps, scrolls and types for you. OpenAI’s Skydive and the open-source Freefall do this on a computer. Opalo does it on the phone. Once it’s installed and paired, you can unplug the Mac.

> **“Open Spotify and go to Your Library.”**<br>
> **“Keep the music playing and open Calculator.”**<br>
> **“Find a top rated biryani place on Google Maps, have ChatGPT write the invitation for Friday, and save it as a draft in Gmail.”**

> [!NOTE]
> **Unofficial iOS client · v1.0 · iOS 27**<br>
> This independent project has no affiliation with or endorsement from OpenAI, Apple or Freefall. The connection is experimental, and service changes can break sign-in or live sessions.

| A request in progress | Asking before it sends |
|:--:|:--:|
| <img src="site/assets/screen-working.webp" width="260" alt="Opalo on iPhone listing each step of a request that uses Google Maps, ChatGPT and Gmail"> | <img src="site/assets/screen-asks.webp" width="260" alt="Opalo on iPhone asking whether to send a receipt on WhatsApp"> |

Both screens show made-up requests.

## Requests across several apps

Say the whole job once. Opalo reads what it needs in one app, keeps a note of it, and types it into the next.

### Three real runs

**LinkedIn to ChatGPT to Gmail** · Three apps, 30 steps, about 3 minutes 30 seconds.

> “Open the first job in Jobs on LinkedIn and read it, ask ChatGPT for a short sample cover note for it that could suit any applicant, and leave that note as a new draft email in Gmail. Don’t send the email and don’t apply.”

<a href="https://hemal08ce094.github.io/opalo-skydive/#across"><img src="site/assets/journey-note.webp" width="100%" alt="LinkedIn’s job list, with Opalo’s window checking the screen; A job page on LinkedIn while Opalo reads it; ChatGPT thinking after Opalo sent it the details of the job; ChatGPT’s finished cover note as Opalo taps the copy button; The same cover note in a Gmail draft with no recipient"></a>

**Google Maps to ChatGPT to Gmail** · Three apps, about 3 minutes 30 seconds to the draft. Afterwards Opalo misread Gmail’s “Draft saved” message and wrote a second, plainer draft it didn’t need.

> “Find a highly rated biryani restaurant in Dubai on Google Maps and read its page, ask ChatGPT to write a short dinner invitation for Friday at 8 pm with that restaurant’s name, rating and address, and leave the invitation as a new draft email in Gmail. Don’t send the email and don’t book anything.”

<a href="https://hemal08ce094.github.io/opalo-skydive/#across"><img src="site/assets/journey-dinner.webp" width="100%" alt="Biryani restaurants in Dubai on Google Maps, filtered to top rated; Golden Biryani Restaurant’s page on Google Maps; ChatGPT’s dinner invitation with the restaurant’s name, 4.4 rating and address; The same invitation in a Gmail draft with no recipient"></a>

**Compare two products on Amazon** · One app, 27 steps, about 3 minutes 40 seconds.

> “Compare the Sony WH-1000XM5 and the Bose QuietComfort Ultra headphones on Amazon and tell me which is better value. Don’t buy anything or add anything to the basket.”

<a href="https://hemal08ce094.github.io/opalo-skydive/#across"><img src="site/assets/journey-amazon.webp" width="100%" alt="Amazon’s search results, where Opalo is looking for the Sony WH-1000XM5; The Sony WH-1000XM5 page on Amazon, rated 4.4; Amazon’s search results for the Bose QuietComfort Ultra; The Bose QuietComfort Ultra page on Amazon, rated 4.3; Opalo’s comparison: Sony at ₹22,490, rated 4.4, and Bose at ₹37,900, rated 4.3"></a>

Recorded on 2 January 2027 on an iPhone 16 Pro, using a development build newer than the beta and an open model on my own server. These are the runs that worked. Others that day failed, and yours may too. Private details are covered, and detours are left out of the pictures. The [website](https://hemal08ce094.github.io/opalo-skydive/#across) shows each screen larger, with a caption.

### More to ask

| You say | Apps | What moves between them |
|---|---|---|
| “Compare two nights in Lisbon next weekend on Airbnb and Booking.com, then message the better one to Sam on WhatsApp.” | Airbnb, Booking.com, WhatsApp | It runs the same search twice and notes each place’s name, price and rating. Then it picks one, writes the message from those notes and asks you before it taps Send. |
| “Open the restaurant I saved on Instagram, check its reviews on Google Maps and see what an Uber there costs.” | Instagram, Google Maps, Uber | The restaurant’s name comes from the post and becomes the search in Google Maps. The address from Google Maps becomes the destination in Uber. It tells you the fare and leaves the booking to you. |
| “Find the Sony WH-1000XM5 on Amazon and eBay, and add both prices to my shopping page in Notion.” | Amazon, eBay, Notion | It keeps the price, seller and delivery date from each listing, then types them into the Notion page you named. Nothing goes in a basket. |
| “Take the last three songs I liked on Spotify and find a live version of each on YouTube.” | Spotify, YouTube | It notes three titles and artists, then searches YouTube once for each. If one has no live version, it says so and carries on with the others. |

**How the details travel.** Apps on an iPhone can’t see inside each other. Opalo reads the words on screen, as you would, and after every step it updates a short note of what’s finished, what’s left and what it learned. When an answer needs a whole page, it scrolls to the end and keeps the page until the request is done. If a step changes nothing, it tries another way or tells you what’s missing.

**What to expect**

- The four requests in the table are ideas to try, not recorded runs. Long requests can take minutes, and they can go wrong, so watch the screen.
- They need a capable model, such as OpenAI, Claude or Gemini with your own key. Apple’s on-device model is best for short requests.
- With an API-key model, Opalo asks before it sends, pays or deletes, unless you turn on Autonomous Drive. Signing in is always yours to do.
- It carries words and numbers. A photo or file can only move if the app has its own Share button for it.

The apps named here belong to their owners, who have no connection to this project.

## Models

Choose one in **Settings → Model**. Your choice decides what leaves the phone.

| Model | What it receives | What you need |
|---|---|---|
| ChatGPT voice (default) | Your live screen and microphone | A ChatGPT account with Skydive access |
| Apple on-device | Nothing leaves the iPhone | Apple Intelligence. Best for short, clear requests |
| OpenAI, Claude or Gemini | Your request and the text on screen. Screenshots only if you turn them on | Your own API key. The provider may charge you |
| Other server | The same as above, sent to the address you enter | An HTTPS service with OpenAI-style chat |

## First session

These steps use ChatGPT voice, the default.

| | On your iPhone |
|:--:|:--|
| **01** | **Connect ChatGPT.** Approve sign-in on OpenAI’s page. The app saves your session in the iPhone Keychain. |
| **02** | **Set up phone control.** Keep Wi-Fi on and your phone upright. Allow Local Network access and Opalo’s own local VPN, which is built in, so there’s no other VPN app to install. If prompted, follow the pairing instructions below. |
| **03** | **Start session.** Confirm sharing and allow the microphone. Wait for **Listening**, then say *“Open Calculator and tap seven.”* |
| **04** | **Check the result.** Tap the Live Activity to return to Opalo. Choose **Pause** to take a break or **Stop session** to finish. |

<details>
<summary><strong>Pair this iPhone for the first time</strong></summary>

In **Settings → Phone control**, tap **Start pairing**. Wait for six digits to appear before leaving Opalo. Open the iPhone’s **Settings → Privacy & Security → Developer Mode**, select **Opalo**, and enter the code. Keep it private.

Return to Opalo and tap **Done** when the screen and touch checks finish. Future sessions reuse the saved pairing.

</details>

<details>
<summary><strong>Using Tailscale or another VPN?</strong></summary>

Opalo’s [embedded tunnel](Docs/embedded-tunnel.md) routes phone-control traffic back to the iPhone. Activating it can disconnect another VPN, including Tailscale. Stopping voice control leaves the tunnel available for the next session.

To turn it off, open **Settings → Phone control → … → Disconnect** in Opalo. Reconnect your usual VPN if needed.

</details>

## Build for iPhone

Use a **physical iPhone running iOS 27** with Developer Mode enabled. On the Mac, select Xcode 27, prepare the phone in Xcode, and use an Apple development team that supports the Network Extensions capability.

Install Git, Python 3, XcodeGen, ripgrep and Rust via rustup. Ensure both `cargo` and `rustup` are on your path.

```sh
git clone https://github.com/hemal08ce094/opalo-skydive.git
cd opalo-skydive
cp Config/Local.xcconfig.example Config/Local.xcconfig
```

Set your unique bundle ID and team ID in the ignored local configuration.

```xcconfig
PROBE_BUNDLE_ID = com.example.skydive
PROBE_TEAM = YOUR_TEAM_ID
```

```sh
bash Scripts/build-macos.sh
open CellUseDemo.xcodeproj
```

The [build script](Scripts/build-macos.sh) fetches the pinned dependencies, builds the Rust bridge, generates the Xcode project, compiles an unsigned device build, and runs the Swift package tests. Select the **CellUseDemo** scheme and your iPhone in Xcode. Choose **Product → Run** to sign and install **Opalo**.

## Opening apps

Try “Open Spotify”, “Open Clock” or “Open Apple Maps”. Opalo keeps one app-service connection per paired session and handles launches alongside screenshot capture. It doesn’t terminate running apps or pass arguments. If the app service is unavailable, Opalo can still use Home or Search. Check the destination since a successful request doesn’t guarantee the app came to the front.

Use **Settings → Open apps directly** to turn this feature on or off. **Usage & history** separates time waiting for a launch request to be picked up, time spent in the app service and time waiting for the next screen.

For a fixed alarm routine, create a shortcut called **Skydive Alarms** in Apple Shortcuts. Choose your usual alarms and set the action to **Turn On** so running it twice doesn’t turn them off. Test it, then enable **Settings → Use my alarm shortcut**. Say “Run my alarm shortcut” from the listening screen. Only enable this if you trust the shortcut, since it can run all its actions. Opalo sends no parameters and allows one attempt per session. Requests for specific time ranges still use visual control in Clock.

## Privacy and control

> [!IMPORTANT]
> With ChatGPT voice, **Start session** shares your microphone and entire screen, including visible notifications. After the first confirmation, sharing starts with one tap. Returning to the app keeps sharing active until you pause or stop.

- **Your controls** · Use **Settings → Ask before sharing next time** to restore the confirmation. Sign out in Settings to remove the saved ChatGPT session.
- **Your data** · The local report records timings, command categories and outcomes. It excludes screenshots, audio, transcripts, typed text and coordinates. Opalo keeps the latest 20 reports on this iPhone, including start dates and build numbers. Use **Settings → Usage & history → Delete history** to clear them.
- **Your usage** · **Settings → Usage & history** shows available account limits and estimates the change during a session. Rounding, delayed updates and other activity can affect the estimate.
- **Your safety** · A delivered tap can still hit the wrong target. Supervise actions, silence sensitive notifications and pause before opening private screens. Avoid purchases, passwords and destructive actions.

### Starting with the Action Button

On supported iPhones, open **Settings → Action Button → Shortcut → Choose a Shortcut** and select **Start Opalo**. Press and hold the button to launch the app. The shortcut requires local authentication and follows the same sign-in, setup and sharing preferences as the Start button. It leaves an active or paused session alone.

### Reading feedback and reviewing a run

The compact Dynamic Island shows five microphone bars while listening, and switches to a short preview when Opalo replies. The app checks the latest sound levels every 40 ms while backgrounded and skips redundant updates. The flower turns as Opalo performs actions or changes state. iOS controls how often the display refreshes. Press and hold to read the full preview. Opalo asks iOS to expand the Island only for answers, explicit spoken replies, and issues or questions for you. Routine UI actions stay quiet. Progress updates stay quiet. iOS controls expansion and may play a sound. If screen updates or touch control stall, press and hold the Island for recovery instructions.

Choose **Settings → Hide reply previews** to keep reply text in Opalo. If Live Activities are unavailable, you can still read answers in the app.

Tap the **speech bubbles** at the top left to read, copy or share a reply. The latest 30 replies are stored in a protected file on this iPhone, excluded from backups and separate from run reports. Swipe to delete one, use the trash button to clear all, or sign out to erase history. Opening replies keeps the current session sharing. Pause first to keep past answers off the shared screen.

Open **Settings → Usage & history** and choose a run. The timeline shows when a command arrived for processing, how long it spent waiting in the queue, and how long the app waited for a new screen after delivery. The scroll categories describe finger travel as a fraction of the screen (8%, 25%, or 64%). Actual list movement depends on the app. The timeline keeps the latest 512 events per run. Help and reply events record their category only.

### Screen capture and microphone

Opalo streams a sequence of screenshots over WebRTC. It skips duplicate frames, waits for fresh images after taps and checks whether a list is still moving after a scroll. Fast animations can still make the next action take longer.

Use **Settings → Test microphone** to check sound locally without starting a session. **Test phone control** checks screenshot capture over the local VPN. Neither test sends audio or screenshots to OpenAI.

<details>
<summary><strong>Why we left out HEVC capture and Automation Mode</strong></summary>

- **HEVC display streaming.** During testing, both Opalo and Voice Memos received silence, even after Opalo closed. Restarting the iPhone restored sound. An [Apple engineer explains](https://developer.apple.com/forums/thread/837948) that interactive Device Hub sessions disable microphone and camera input for privacy. That makes the display service a likely cause. We couldn't confirm why the silence persisted or isolate the codec itself.
- **Automation Mode.** We tried reading the accessibility state of switches before tapping them. iOS sometimes requested a passcode on every session, startup could stall, and the automation indicator sometimes remained after Stop. This build uses screenshots to locate controls. Check important results, especially alarms.

</details>

## Inside the app

| Layer | What it does |
|---|---|
| [SwiftUI](Examples/CellUseDemo/GlideHome.swift) · [Metal](Examples/CellUseDemo/SkydiveGlass.swift) | Renders the glass mark and manages session controls. The animation respects Reduce Motion. |
| [WebRTC](Examples/CellUseDemo/GlideLive.swift) | Carries microphone audio, screen frames, commands and acknowledgments directly between the phone and Opalo. |
| [Frame processing](Examples/CellUseDemo/SkydiveRenderer.swift) | Resizes screen images off the main thread and skips identical frames when the screen is idle. |
| [Touch delivery](Examples/CellUseDemo/GlideCommands.swift) | Maintains contact through a drag and rejects queued input from an earlier screen after navigation. |
| [Live Activity](Examples/SkydiveActivity/SkydiveWidget.swift) | Shows sharing status on the Lock Screen and short replies in the expanded Dynamic Island. |
| [Local diagnostics](Examples/CellUseDemo/GlideDiagnostics.swift) | Records the last run and separates screen processing time from command execution. |

<details>
<summary><strong>Run the app checks on macOS</strong></summary>

```sh
set -e
for check in audio live reconnect login diagnostics renderer glass; do
  bash "Scripts/test-${check}.sh"
done
```

The glass test needs a Metal-capable Mac. These checks cover local behavior. Voice recognition, account access and accurate placement on the Home Screen still require a physical-device test.

</details>

## Questions

### Is there a mobile version of Skydive?

OpenAI offers [Skydive](https://openai.com/index/meet-skydive/) in the ChatGPT desktop apps for Mac and Windows. Opalo is a separate, unofficial app that brings the same idea to iPhone.

### Is there a mobile version of Freefall?

[Freefall](https://github.com/walidboulanouar/freefall) is an open-source agent for desktop computers. Opalo is a different project by a different author. If you want to talk to an agent and have it tap through apps on an iPhone, that is what Opalo does.

### How do the three compare?

| | Opalo | OpenAI Skydive | Freefall |
|---|---|---|---|
| Controls | iPhone apps | Computer apps | Computer apps |
| Runs on | iOS 27 | ChatGPT desktop app for Mac and Windows | Mac, with Windows and Linux in preview |
| Models | ChatGPT voice, Apple on-device, OpenAI, Claude, Gemini or your own server | OpenAI’s | OpenAI, Claude, Gemini, OpenRouter or a local model |
| Source code | Published to read, see [License](#license) | Closed | Open, MIT |

Checked on 1 January 2027.

### Does it need a jailbreak, or a Mac while it runs?

No to both. It uses Developer Mode and iOS 27’s nearby-device pairing. Some iPhones have to be connected to a Mac with Xcode once.

### Does it work on iPad or Android?

No. It runs on iPhone only.

## Future features

**Optional spoken replies** · Opalo could use Grok text-to-speech to read replies aloud while you’re using another app. Only the reply text would go to Grok. Opalo would keep handling microphone input and phone control, and you could still read each reply in your inbox.

## Credits

Opalo: Skydive is by Hemal Modi. Parts are by Juan Quenga, used with written permission. It is built on [cell-use](https://github.com/Raynan00/cell-use/tree/61871a1df2ffe9850c13b599318b6c4e4292daee), [DeviceHub](https://github.com/JaviSoto/device-hub-ios), [idevice](https://github.com/jkcoxson/idevice) and [WebRTC](https://github.com/stasel/WebRTC). The live connection follows [Freefall’s protocol notes](https://github.com/colonelpanic8/freefall/blob/main/docs/protocol.md).

This project is independent of OpenAI. See [CHANGES-OPALO.md](CHANGES-OPALO.md) for what is new, and [LICENSE](LICENSE), [NOTICE](NOTICE) and [third-party notices](THIRD_PARTY_NOTICES.md) for attribution.

## License

Files marked “Copyright © 2026 Hemal Modi. All rights reserved.” are published to read. They are not open source, and using them needs written permission. Code from cell-use and the parts by Anand Agarawala stay under the [Apache License 2.0](LICENSE). Libraries keep their own licenses.

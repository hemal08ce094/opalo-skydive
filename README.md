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

Recorded on 2 January 2027 on an iPhone 16 Pro, using an open model on my own server. These are the runs that worked. Others that day failed, and yours may too. Private details are covered, and detours are left out of the pictures. The [website](https://hemal08ce094.github.io/opalo-skydive/#across) shows each screen larger, with a caption.

**What to expect**

- Long requests can take minutes, and they can go wrong, so watch the screen.
- They need a capable model, such as OpenAI, Claude or Gemini with your own key.
- With an API-key model, Opalo asks before it sends, pays or deletes, unless you turn on Autonomous Drive. Signing in is always yours to do.

The apps named here belong to their owners, who have no connection to this project.

## Models

Choose one in **Settings → Model**. Your choice decides what leaves the phone.

| Model | What it receives | What you need |
|---|---|---|
| ChatGPT voice (default) | Your live screen and microphone | A ChatGPT account with Skydive access |
| Apple on-device | Your request and screen stay on the iPhone | Apple Intelligence. Best for short, clear requests |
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
<summary><strong>Start without Wi-Fi</strong></summary>

Pair on Wi-Fi first. After that, Opalo can start on mobile data. iOS refuses the local connection while the phone has only mobile data, so Opalo shows these steps when it sees no Wi-Fi:

1. Tap **Start session**.
2. When Opalo asks, turn on Airplane Mode in Control Center.
3. When it says it’s connected, turn Airplane Mode off. The session then starts by itself.

A session started on Wi-Fi can carry on when you move to mobile data. This is tested on one iPhone 16 Pro so far, and isn’t in the TestFlight beta yet.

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

## Privacy and control

> [!IMPORTANT]
> With ChatGPT voice, **Start session** shares your microphone and entire screen, including visible notifications. After the first confirmation, sharing starts with one tap. Returning to the app keeps sharing active until you pause or stop.

- **Your controls** · Use **Settings → Ask before sharing next time** to restore the confirmation. Signing out removes the saved ChatGPT session.
- **Your data** · Requests, replies and run reports stay on this iPhone until you delete them.
- **Usage statistics** · The TestFlight beta sends anonymous counts to PostHog: where setup, sessions or requests fail, how long they took, whether you were on Wi-Fi or mobile data, crashes, and your iPhone model, iOS version and language. They never include what you say, app names, messages or anything on screen. Turn them off in **Settings → Share anonymous usage statistics**. Builds you make yourself send nothing.
- **Your safety** · A tap can still hit the wrong target. Supervise actions, silence sensitive notifications and pause before opening private screens.

[Using Opalo](Docs/using-opalo.md) covers the Action Button, replies, run reports, opening apps and how it works inside.

## Questions

### Is there a mobile version of Skydive?

OpenAI offers [Skydive](https://openai.com/index/meet-skydive/) in the ChatGPT desktop apps for Mac and Windows. Opalo is a separate, unofficial app that brings the same idea to iPhone.

### Is there a mobile version of Freefall?

[Freefall](https://github.com/walidboulanouar/freefall) is an open-source agent for desktop computers. Opalo is a different project by a different author. If you want to talk to an agent and have it tap through apps on an iPhone, that is what Opalo does.

[See how the three compare](https://hemal08ce094.github.io/opalo-skydive/#compare).

### Does it need a jailbreak, or a Mac while it runs?

No to both. It uses Developer Mode and iOS 27’s nearby-device pairing. Some iPhones have to be connected to a Mac with Xcode once.

### Does it work on iPad or Android?

No. It runs on iPhone only.

## License

Files marked “Copyright © 2026 Hemal Modi. All rights reserved.” are published to read. They are not open source, and using them needs written permission. Code from cell-use and the parts by Anand Agarawala stay under the [Apache License 2.0](LICENSE). Libraries keep their own licenses. Attribution is in [NOTICE](NOTICE), [third-party notices](THIRD_PARTY_NOTICES.md) and [CHANGES-OPALO.md](CHANGES-OPALO.md).

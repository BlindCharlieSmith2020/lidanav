# Installing Lidanav with a free Apple Account

Lidanav isn't on the App Store, so you build it in the cloud, then sign it with your own Apple Account and install it on your iPhone. You don't need a Mac or a paid developer account.

Overview:

1. A cloud Mac builds an unsigned file called Lidanav.ipa. Use GitHub Actions (part A) or Codemagic (part B).
2. Sideloadly (part C) or AltStore (part D) on a Windows PC or Mac signs it with your free Apple Account and puts it on your iPhone.
3. Turn on Developer Mode and trust your Apple Account on the iPhone (part E).
4. Every 7 days the signature expires and you sign it again (part F).

If you already have a Lidanav.ipa file, for example one your assistant put on Google Drive, skip parts A and B and go straight to part C (Sideloadly) or part D (AltStore).

## Part A: build Lidanav.ipa with GitHub Actions

You need a free GitHub account.

1. Sign in to github.com and create a new repository, for example "lidanav". It can be public or private. Public repositories get free build time without limits. Private repositories get a monthly allowance, and Mac builds use it up 10 times faster, though one Lidanav build only takes about 10 minutes.
2. Put the Lidanav project files in the repository. Unzip Lidanav-src.zip, then upload everything in the lidanav folder. Make sure the hidden folder named ".github", with "workflows/build-ipa.yml" inside it, gets uploaded too. Some file pickers skip hidden folders. If that happens, use "Add file", then "Create new file", type the name `.github/workflows/build-ipa.yml`, and paste in the contents of that file. Your assistant can also do this step for you once GitHub is connected.
3. Open the repository's Actions tab. If asked, choose to enable workflows.
4. Choose the "Build unsigned Lidanav IPA" workflow, then "Run workflow", then "Run workflow" again to confirm. It also runs on its own every time something changes on the main branch.
5. Wait about 10 minutes. When the run shows a green tick (Success), open it.
6. Under Artifacts, download "Lidanav-unsigned-ipa". It comes as a zip file. Unzip it to get Lidanav.ipa.

If the run fails, a red cross is shown. Download the "xcodebuild-log" artifact and send it to your assistant.

## Part B (alternative): build Lidanav.ipa with Codemagic

Codemagic has a free tier with Mac build minutes each month. It also needs the project in a Git repository, on GitHub, GitLab or Bitbucket.

1. Sign up at codemagic.io with your GitHub, GitLab or Bitbucket account.
2. Add the application and choose the Lidanav repository. Codemagic finds the codemagic.yaml file on its own.
3. Start a new build and choose the "Lidanav unsigned IPA" workflow.
4. When the build finishes, download Lidanav.ipa from the build's Artifacts.

## Part C: install with Sideloadly (Windows or Mac)

What you need: your iPhone, its USB cable, a Windows PC or Mac, your Apple Account email address and password, and Lidanav.ipa.

Sideloadly's window may not work well with screen readers. For the first install, sighted help might make it easier.

On Windows, first install iTunes and iCloud from Apple's website. Use the versions downloaded from apple.com, not the Microsoft Store versions, because Sideloadly needs them.

1. Download Sideloadly from sideloadly.io and install it.
2. Plug the iPhone into the computer. On the iPhone, choose Trust when asked if you trust this computer, and enter your passcode.
3. Open Sideloadly. Your iPhone should be selected in the device list.
4. Choose the IPA button and pick Lidanav.ipa, or drag Lidanav.ipa onto the Sideloadly window.
5. Type your Apple Account email address in the Apple ID box.
6. Choose Start. Enter your Apple Account password when asked, and the two-factor code sent to your devices.
7. Wait until Sideloadly says "Done". Lidanav is now on your Home Screen, but it won't open until you finish part E.

Privacy note: Sideloadly sends your sign-in only to Apple, to create a free 7-day signing certificate. If you'd rather not use your main Apple Account, you can create a separate free Apple Account just for sideloading.

## Part D (alternative): install with AltStore

1. Install AltServer from altstore.io on your Windows PC or Mac. On Windows it also needs iTunes and iCloud from apple.com.
2. Plug the iPhone in and trust the computer.
3. Use AltServer to install AltStore on the iPhone, signing in with your Apple Account.
4. After part E, open AltStore on the iPhone, go to My Apps, choose the plus button and pick Lidanav.ipa. Save it to the Files app first, for example from iCloud Drive or Google Drive.

AltStore can refresh apps by itself over WiFi when the iPhone and the computer running AltServer are on the same network.

## Part E: first-time steps on the iPhone

Developer Mode, once per iPhone:

1. Open Settings, then Privacy & Security.
2. Scroll to the bottom and choose Developer Mode. It only appears after a sideloaded app has been installed.
3. Turn Developer Mode on, and choose Restart.
4. After the restart, unlock the iPhone. When asked to turn on Developer Mode, choose Turn On and enter your passcode.

Trust your Apple Account as a developer, once per Apple Account:

1. Open Settings, then General, then VPN & Device Management.
2. Under Developer App, choose your Apple Account email address.
3. Choose "Trust" followed by your email address, then Trust again to confirm.

Now open Lidanav. Read the safety notice and choose "I understand". The first time you start scanning, allow camera access.

## Part F: every 7 days

With a free Apple Account, apps you sign yourself stop opening after 7 days. Your settings are kept.

- With Sideloadly, plug the iPhone in and install the same Lidanav.ipa again, as in part C. Sideloadly also has an automatic refresh option that does this over WiFi while the computer is on.
- With AltStore, open AltStore, go to My Apps and choose Refresh All. It also refreshes in the background when AltServer is running on the same WiFi.

Free Apple Account limits: up to 3 sideloaded apps at once, and up to 10 new app IDs each week. Lidanav uses one.

## Getting a new version

When there's a new version, build it again (part A or B), then install the new Lidanav.ipa over the old one with Sideloadly or AltStore. Your settings stay.

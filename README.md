# Glasses Ask

An iPhone app for Ray-Ban Meta glasses. Tap **Ask**: the glasses take a snapshot, Claude follows your
instructions for the current task, and the answer is spoken through the glasses.

Tasks are edited on the main screen and save as you type. Use **Switch task** to change between them.
The photo button at the top left runs the current task on a picture from your library, so you can test
the AI and speech without glasses.

## Set up

### 1. Build it (no Mac needed)

1. Create an empty **private** repository on GitHub.
2. From this folder:

   ```
   git remote add origin https://github.com/YOUR-NAME/YOUR-REPO.git
   git push -u origin main
   ```

3. Open the repository's **Actions** tab. When **Build iPhone app** finishes, download the **GlassesAsk**
   artifact and unzip it to get `GlassesAsk.ipa`.

### 2. Install it on your iPhone

1. Install [Sideloadly](https://sideloadly.io) on Windows and connect the iPhone by USB.
2. Drop `GlassesAsk.ipa` in, enter your Apple ID and start.
3. On the iPhone, turn on **Settings > Privacy & Security > Developer Mode**, then trust your Apple ID
   under **Settings > General > VPN & Device Management**.

With a free Apple ID the app stops opening after 7 days and has to be installed again. Your tasks and key
are kept if you install over the top. A paid Apple developer account lasts a year.

### 3. Turn on Developer Mode for the glasses

1. Create an account at the [Wearables Developer Center](https://wearables.developer.meta.com/), complete
   identity verification and set a test account. Meta has required this since December 9, 2026.
2. In the Meta AI app: **Settings > App Info**, tap **App version** five times, turn on **Developer Mode**.

### 4. Connect

1. In Glasses Ask, open **Settings** and save a Claude API key from the
   [Claude Console](https://platform.claude.com/). API use is billed separately from a claude.ai plan.
2. Tap **Connect glasses** and approve in the Meta AI app.
3. Put the glasses on and tap **Ask**. The first time, approve camera access in the Meta AI app.

## Project layout

- `App/`: screens, glasses camera, speech
- `Core/`: tasks, Claude request and reply handling, with tests (`swift test --package-path Core`)
- `project.yml`: app settings; the Xcode project is generated from it by XcodeGen

## Before any public release

- Switch the camera from Bluetooth Classic to Wi-Fi: add the Hotspot entitlement and the local network
  entries from Meta's setup guide, and remove the `external-accessory` entries.
- Move the Claude API key to a server.
- Register the app with Meta and fill in `MetaAppID` and `ClientToken`.

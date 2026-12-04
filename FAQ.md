<img src="https://ilyashallak.de/romm-app-icon.png" alt="RomM app icon" width="96">

# Frequently Asked Questions

Also online, with a table of contents: [ilyashallak.de/romm/guide](https://ilyashallak.de/romm/guide)

## Getting started

### What does this app do?

It is a client for your own RomM server.
It shows your game library, lets you download games to your device, and plays them right here.

The five tabs are the whole app:

**Home** is your starting point, with the games you played last and the ones recently added to the server.
**Platforms** lists your systems, sorted, searchable and filterable.
**Collections** holds your own collections plus automatic ones like Favorites.
**Downloads** shows everything stored on this device, grouped by system, with how much space it takes.
**Search** looks through your whole library at once.

![The Home tab with Continue Playing and Recently Added, and the tab bar at the bottom](https://ilyashallak.de/media/romm-guide-home.png)

### How do I connect to my server?

Enter your server's address on the setup screen, for example `https://romm.example.com` or a local one like `http://192.168.1.10:8080`.
Then tap **Sign in with Browser** and approve this device in the browser that opens.
No password is typed into the app.

Under **Other sign-in options** you can also sign in:

- with your **username and password**,
- or with an **API token** from your RomM server settings, typed in or scanned as a QR code.

### How do I play games in the app?

Open **Settings** and turn on **In-App Emulator**.
It is off until you do, and the play options stay hidden until then.

This section only exists in TestFlight builds.
The App Store version has no emulator at all, so if you are looking for it there, that is why you cannot find it.

### Which systems can I play?

Game Boy, Game Boy Color, Game Boy Advance, NES, SNES, Nintendo DS, Nintendo 64, Sega Genesis, PlayStation and PC Engine.

### PlayStation games ask for a BIOS

PlayStation emulation needs the original BIOS files, which cannot ship with the app.
Go to **Settings > BIOS Files** and download them from your server, provided you put them there.

## Connecting to your server

### I can sign in from Safari, but the app says "Invalid username or password"

This is the most common report by far, and there are three usual causes.

**Your server uses OIDC or SSO.**
Tap **Sign in with Browser** on the setup screen instead of typing a password.
Your account has no local RomM password in that case, so username and password can only fail.
The browser handles the sign-in and you approve the app from there.

**Something sits in front of RomM and asks for a login first.**
Authelia, Cloudflare Access and similar gatekeepers show their own page in a browser, and the app never sees it.
It just gets rejected.
Either exempt the RomM API from that gatekeeper, or reach the server on a route that skips it.

**Your password manager pasted a trailing space.**
Type the password by hand once to rule that out.

### The app cannot reach my server, but the browser can

Enter the address with `http://` or `https://` in front.
The app does not add it for you, and without it the address is rejected before any connection is attempted.

Include the port if your server uses one, for example `http://192.168.1.50:8080`.

For a local IP address, iOS asks for permission to find devices on your network the first time.
Deny it and every connection fails while the browser keeps working, because the browser has its own permission.
You can grant it later under **Settings > RomM > Local Network**.

### It says my server version is not supported

The app supports RomM **4.1.0 through 5.2.0**.

Outside that range you can still continue: the setup screen offers to sign in anyway.
Expect the odd rough edge, since a newer server may answer in ways this version of the app does not know yet.

### I signed in, but tapping a platform shows "Network connection error"

The login succeeded and the app can see your library, so the address and credentials are fine.
What fails is loading the games of a single platform.

This is usually a reverse proxy cutting off a large response, or a server that is still scanning.
Try a platform with only a few games.
If that one loads and a big one does not, the size of the response is the problem, and the proxy timeout or body limit is worth a look.

### Can the app use my home address at home and a public one on the go?

Yes.
Open **Settings**, tap **Alternative URL** under **RomM account** and enter the second address.
Whenever the server URL cannot be reached, the app switches to the alternative one.
Leave it empty to always use the server URL.

### How do I sign out or connect to a different server?

Open **Settings** and scroll to **RomM account**.

- **Logout** signs you out.
- **Reset Configuration** deletes all settings, including your server and credentials, and takes you back to the setup screen.

## Your library

### How do I make my own collections?

Open the **Collections** tab and tap **Add**.
Give the collection a name, optionally a description, and choose whether it is public or private.
Public collections are visible to everyone on your server, private ones only to you.

To put a game in a collection, open the game and tap the folder button next to the favorite heart.

The tab also shows **Virtual Collections**, which your server builds by itself.

### Can I add games to my server from the phone?

Yes.
Tap your profile picture on **Home**, open **Add ROM**, pick the file and the platform it belongs to.
After the upload the server scans the file and adds it to your library.

You can also share a ROM file from another app, such as Files, straight to RomM.
**Uploads** in the same menu shows what is still on its way.

### How do I scan my library for new games?

Tap your profile picture on **Home** and open **Library Scan**.
Scan all platforms, or pick single ones to keep the scan short.

The entry only shows up if your RomM account is allowed to run server tasks, usually an admin account.

## Downloads and other devices

### Do downloads continue in the background?

Yes, downloads keep going while the app is in the background or closed.
They stop if you force quit the app from the app switcher.

The **Downloads** tab shows a badge with the number of active downloads.
Open the download queue there to follow progress, cancel or retry a download.

### Can I send games to a handheld or another device?

Yes, to any device you can reach over SFTP, for example a handheld running Linux.
Open the game and tap **Send to Device**.

The first time, tap **Add Remote Device** and enter a name, the host name or IP address, the port and your login, either a password or a private key.
Then pick the target folder on the device and send the game.

## Playing games

### There is no Play button, only Download

Games are played from your device, not streamed from the server, so a game has to be downloaded once before it can start.
After the download finishes, the Play button appears in the same place.

You can also start any downloaded game from the **Downloads** tab.

### I start a game and get asked about save states

That dialog appears when the game already has save states.
Pick one to continue where you left off, or start a new game and leave them untouched.
Without save states the game just starts.

### Which emulator engine should I use?

The app picks one for you, and in most cases that is the right answer.

The **native** engine runs on your device and is the faster, better integrated one, with save states, controller support and controller skins.
The **web** engine runs the emulator your server ships and needs a connection while you play.

You can force one under **Settings > Emulator Engine**.

### The on-screen buttons cover the game

Connect a physical controller and the on-screen skin disappears on its own.
While it is hidden you can drag the game up and down with one finger to place it where you want it, and set its size in the in-game menu.

### Can I play with another emulator app instead?

Yes, with **Delta**, **Manic EMU**, **Provenance** or **RetroArch**.
Go to **Settings > Emulator Engine**, tap **Add an emulator app** and follow the steps: pick the app, install it if needed, and choose its save folder.
In the App Store version the entry is called **Emulator App**.
From then on **Play** hands the game to that app.

The first hand-over works a little differently per app, the setup tells you what to expect.
Some take the game from the share sheet, others get it from the clipboard and you paste it there once.
After that the game opens there straight away.

The save folder is optional, but with it the app's saves can be synced back to your server, see **Are saves from my emulator app synced too?**

![Emulator settings with the Play with picker and RetroArch added as an emulator app](https://ilyashallak.de/media/romm-guide-emulator-settings.png)

### Can I play on my TV?

Yes.
Connect the phone to a TV, by cable or with **Screen Mirroring** from Control Center.
The app cannot start mirroring by itself, that step is always yours.

Then open **Settings > Play on TV**, it shows up once **In-App Emulator** is on:

- **Play on TV** sends just the game, full screen at the TV's resolution, instead of mirroring the phone.
- **Dim phone screen** turns the phone dark while the game is on the TV and a controller is connected. A tap brings it back.
- **Phone as Controller** shows the game only on the TV and turns the phone into the touch controls.

![Play on TV settings with the options Play on TV, Dim phone screen and Phone as Controller](https://ilyashallak.de/media/romm-guide-play-on-tv.png)

A cable has almost no lag, AirPlay adds roughly 100 ms.
For fast games, a USB-C to HDMI adapter is the better choice.

## Save games

### What is the difference between a save and a save state?

A **save** is what the game itself writes when you save inside it, on the cartridge so to speak.
It survives everything and is the one the game knows about.

A **save state** is a snapshot of the emulator, taken at any moment, and it comes back exactly as it was.
There are 21 slots per game, numbered 0 to 20.
Slot 0 is a normal slot like any other, there is nothing special about it.

Use saves for real progress and save states for the tricky passage you would rather not repeat.

### I overwrote the wrong save state

Open the in-game menu and use **Undo Save**.
It puts back what was in the slot before.

There is an **Undo Load** as well, for when you loaded a state and lost what you were doing.

### Are my saves synced with the server?

Not unless you turn it on.
Go to **Settings** and switch on **Cloud Save Sync**.
The switch shows up once **In-App Emulator** is on.

![The Cloud Save Sync switch in Settings](https://ilyashallak.de/media/romm-guide-settings-cloud-save-sync.png)

With it on, the app syncs your saves and save states with your RomM server:

1. Before a game starts, it pulls the newest save from the server.
2. When you stop playing, it pushes your save back.

So you can stop on your iPhone and continue on your iPad, or on any other device connected to your server.

### Where can I see what is synced?

Tap your profile picture on **Home** and open **Save Sync**.
It shows what the server has, which device you are registered as, and what **Sync Now** would do.
Nothing changes until you tap it.

![The account menu with Save Sync, Settings, RetroAchievements and Help](https://ilyashallak.de/media/romm-guide-account-menu.png)

![The Save Sync screen showing this device with saves to upload and download, emulator apps and the Sync Now button](https://ilyashallak.de/media/romm-guide-save-sync.png)

### Will a save I uploaded in the RomM web UI show up in the app?

Yes.
The app takes the newest save for a game, no matter which client uploaded it.
It replaces your local save when it is newer, or when your local save is empty.

An empty save never replaces a real one, in either direction.
So a game you have not played yet on this device cannot wipe your progress on the server.

### The app says there is a save conflict

A conflict means the save changed on this device and on the server since the last sync, for example because you played the same game on two devices.
The app cannot know which one you want, so it asks.

Tap **Resolve** in the game's sync sheet or in **Save Sync**.
You see both versions with date, size and device, and pick one:

- **Keep This Device** uploads your local save.
- **Keep Server** replaces your local save with the server's.

The version you do not keep is backed up on this device first, so nothing is lost.

### Are saves from my emulator app synced too?

Yes, if you chose a save folder when you set up the app under **Settings > Emulator Engine**.
**Save Sync** then reads that folder and uploads a save when it is newer than what the server has.

The app only reads from that folder, it never writes to it.

### Can I use my saves with RetroArch or another emulator?

Saves are stored as `.sav`.
Some emulators, including the mGBA core in RetroArch, expect `.srm` instead.
The contents are the same, so renaming the file works.

## Controllers

### How do I open the in-game menu with a controller connected?

Set a shortcut first, it is off by default.
Go to **Settings > Emulator Engine > Menu shortcut** and pick either **L3 + R3** (press both sticks) or **L1 + R1** (both shoulder buttons).
That combination then opens the menu while you play.

Without a shortcut the menu is only reachable by touch, which is awkward once the phone sits in a controller.

### My controller is connected but the game does not react

On iPad, a connected Bluetooth keyboard can keep the game from listening to the gamepad.
Disconnect the keyboard and try again.

### The buttons are in the wrong place

If your controller uses the Nintendo layout, where A and B are swapped compared to Xbox, turn on the face button swap under **Settings > Emulator Engine**.

### Can two people play together?

Yes, in games that support two players.
Go to **Settings > Second Controller**, it shows up once **In-App Emulator** is on.

Player two can use:

- **A second gamepad.** Pair it in the iOS Bluetooth settings or plug it in. The order they connect in is the order they play in.
- **A second phone.** Turn on **Phone as Second Controller**. The other phone needs the RomM app and the same Wi-Fi, nothing else. It does not have to be signed in.

![Second Controller settings with gamepads, Phone as Second Controller and Play as Controller](https://ilyashallak.de/media/romm-guide-second-controller.png)

### How do I use my phone as a controller?

On the phone that should be the controller, open **Settings > Second Controller** and tap **Play as Controller**.
If the app is not set up yet, you find **Play as Controller** on the welcome screen too, no sign-in needed.

On the other device, switch on **Phone as Second Controller** and start a game.
Both have to be on the same Wi-Fi.

### Can I change how the on-screen controls look?

Yes, the native engine takes Delta controller skins.
Go to **Settings > Controller Skins** and import one from a file or a URL, then pick it per system.
A new skin applies the next time you start a game.

## RetroAchievements

### How do I see my RetroAchievements?

Tap your profile picture on **Home** and open **RetroAchievements**.
Enter your username from retroachievements.org, which is not your RomM login.
There is no password, your RomM server looks your progress up with its own key.

![RetroAchievements screen with the username field](https://ilyashallak.de/media/romm-guide-retroachievements.png)

Your earned achievements then show on each game's page.
Use **Refresh progress** after playing to update them.

The server cannot unlink an account, so the name can be changed later but not removed.

## Things you might not have found

### The same game appears several times

Turn on **Group ROMs** in Settings and versions of the same game collapse into one entry.

If a game exists in several regions, open it and use the picker at the top to switch between the USA, European and Japanese version.

### Jumping through a long list

Lists with many games show an A to Z strip along the right edge.
Tap or drag it to jump straight to a letter.

### Some games have a manual

If your server has a manual for a game, the game's page gets a **Manual** tab that opens the PDF full screen.

### Getting a game off the device

Swipe a game in the Downloads tab to share it, which opens the normal iOS share sheet, or to delete it and free up space.

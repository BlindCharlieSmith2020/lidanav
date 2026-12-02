# Lidanav

Lidanav turns the LiDAR Scanner on an iPhone Pro into vibrations, like the tip of a mobility cane.

Version 1.2 adds a spoken calibration phase. Version 1.1 added a full haptic cane. The virtual tip, about 1.2 metres ahead (you can set this to your own cane length), slides on the ground, clacks when it hits something, falls off a kerb with a thud, and bumps up a step. You can also switch back to Classic, which is the original 1.0 tap rhythm: the closer something is, the faster and stronger the taps.

Lidanav is an experimental aid. Use it alongside your cane or guide dog, never instead of them.

Needs: an iPhone with a LiDAR Scanner (iPhone 12 Pro or later Pro models, including the iPhone 17 Pro), running iOS 17 or later.

For how to build and install it, see INSTALL.md.

## The screen

The screen is kept simple. From top to bottom:

1. Start or Stop. A very large button. Double-tap it to start or stop scanning.
2. Mode. Double-tap to go to the next mode, or swipe up or down on it with VoiceOver.
3. Range. Swipe up or down with VoiceOver to change it by a quarter of a metre, from 0.5 to 5 metres. Things farther away than the range are ignored. In Cane haptic style, the virtual tip length is set separately, in Settings.
4. Status. Says what Lidanav sees right now, for example "Sliding on a smooth surface", "Against an obstacle", "Drop-off", "1.5 metres", "Clear" or "No depth".
5. Settings.

Shortcut: the VoiceOver Magic Tap (two-finger double-tap) starts or stops scanning from anywhere on the main screen.

While scanning, the screen stays awake. Lidanav stops if you lock the phone or leave the app, because iOS doesn't allow the camera to be used in the background. The haptic engine stops at the same time.

## How to hold the phone for Cane feel

Hold the phone like a cane handle, at about hip or waist height, with the back camera facing the same way the cane would point. Tilt it down and sweep it slowly left and right. The virtual tip is one cane-length along that line. If the tip is not in the camera's view, Lidanav will say "Tilt the phone down so the cane tip is in view."

If you would rather hold the phone upright at chest height, turn off "Match the phone's tilt" in Settings and set a pointing angle close to your real cane, about 40 degrees down.

## Calibration (new in 1.2)

The first time you start scanning, Lidanav calibrates before any cane vibrations play. It speaks each step:

1. "Calibrating. Hold the phone the way you usually do when walking, at your usual height and tilt, pointing at the floor a metre or two ahead. Stand still."
2. While you hold steady it says "Good. Hold still.", then counts "2", "1".
3. If something's wrong it tells you: "Too much movement. Hold the phone still.", "Tilt the phone down towards the floor ahead.", "Tilt the phone up a little, towards the floor ahead, not your feet." or "I can't see the floor. Point the phone at open floor a metre or two ahead."
4. After about 3 steady seconds it says, for example, "Calibrated. Phone height 95 centimetres, tilt 40 degrees down. Scanning." Then you feel a confirmation tap, and the cane starts.

If it can't finish within 40 seconds, Lidanav says so and scans anyway, finding the floor by itself as in 1.1.1.

The calibration is saved, so next time scanning starts straight away. To calibrate again:

- the Recalibrate button on the main screen, just below Start,
- the VoiceOver "Recalibrate" action: on the Start button, or anywhere on the main screen, swipe up or down to Recalibrate, then double-tap,
- Settings, then Calibration, then Recalibrate.

Settings also has "Calibrate every time I start" (off by default) and "Forget calibration".

Steps and drop-offs are judged against your calibrated floor. The floor Lidanav uses can't drift more than 12 centimetres from it, and a different surface at the start, such as a low platform, can't become "the floor". Fast sweeps or turns don't count, because depth lags behind fast motion. Readings that flicker and disagree with each other don't count either. Very shallow rays don't count, and far tips need a slightly bigger change. If you stand at a kerb edge for a while, it stays marked as a drop-off and isn't announced again. After about 4 seconds it's accepted as the new floor. Obstacles work exactly as before.

## Modes

Cane mode
: A narrow beam straight ahead. In Cane haptic style this is also where the virtual tip is sampled. Sweep the phone slowly left and right, the way you would sweep a cane. You can change the beam width in Settings, from 2 to 30 degrees. The default is 8 degrees.

Wide scan
: Reports the nearest thing anywhere in a wide area ahead. Good for open spaces and finding gaps, less precise than Cane mode. The virtual tip still works in Cane haptic style.

Drop-off detection
: Tilt the phone down so it points at the ground about 1 to 3 metres ahead. Lidanav also watches the height of the virtual tip, so a kerb or step still feels like a fall and thud, or a bump up. If the phone isn't tilted down enough, Lidanav says "Tilt the phone down towards the ground ahead."

## Vibration patterns

### Cane style (default in 1.1)

Smooth floor
: A soft, fine, low rumble, like the tip rolling or sliding on a smooth floor. This is constant-contact technique.

Rough ground, grass or gravel
: A grainier rumble with little ticks. The ticks get stronger as the surface looks rougher, from the LiDAR depth variation around the tip, and from the scene mesh when it is available.

Two-point touch tap
: Optional, in Settings. The rumble is quiet during the sweep. A crisp tap fires each time you reverse direction, detected from the phone's motion.

Obstacle clack
: A sharp, strong clack when the virtual tip hits something, then a firm, steady press while the cane is resting on it. A harder-looking surface, such as a wall facing the cane, makes a stronger clack.

Drop-off
: The rumble fades to almost nothing, as if the tip has fallen, then a soft thud. This is a kerb, a step down or a hole.

Step up
: A bump, like the tip riding up a step or kerb.

How steps and drop-offs are judged (1.1.1)
: Lidanav first learns where the floor is, from a few steady readings at the tip, then compares every reading with that floor. Only high-confidence LiDAR depth counts, and a step or drop must last several frames (about a tenth of a second) before you feel it. Lost or doubtful depth never counts as a drop-off: the rumble just goes quiet. Tilting the phone doesn't fake a step, because the floor is measured as a height below the phone, not along the cane. If you walk onto the new level, after about a second and a half it quietly becomes the new floor. "Drop-off" and "Step up" are spoken at most once every 3 seconds. Obstacle clacks work the same as in 1.1.

Head-height warning
: A distinct double pulse, separate from the cane feel, because a cane cannot feel overhangs, branches or open truck doors. You can turn this off in Settings.

No depth
: A long soft buzz that fades, every 2 seconds, when Lidanav cannot see any depth and the tip is not already on a surface.

### Classic style (Lidanav 1.0)

Cane taps
: Single taps in a steady rhythm while something is in range. Far away gives slow, soft taps, about one a second. Close gives fast, hard, crisp taps, up to about 14 a second.

Continuous buzz
: Something is very close, about 35 centimetres or less. Stop.

Double buzz
: Buzz-buzz, repeating about every 0.8 seconds, in Drop-off mode. The ground falls away ahead: a kerb, step or stairs down.

Triple tap
: Three quick, sharp taps: something at head height, such as a branch, sign or open truck door, that is closer than what is straight ahead. Only when the phone is held upright. You can turn this off in Settings.

Long soft buzz
: A half-second buzz that fades, every 2 seconds. No usable depth, so Lidanav can't see. This happens when pointing at the sky or very far away, in strong sunlight, or when the camera is covered.

## Settings

Cane feel

- Haptic style: Cane or Classic.
- Sweep technique: Constant contact or Two-point touch, in Cane style.
- Cane length, 0.9 to 1.7 metres. The default is 1.2 metres. Set this to your own cane.
- Match the phone's tilt, on or off. When off, you set a pointing angle from 15 to 70 degrees below the horizon.
- Sensitivity, 20 to 100 percent. Higher sensitivity notices smaller kerbs, bumps and lighter sweep reversals.
- Texture strength, 0 to 100 percent. How strong the sliding rumble and roughness ticks feel. Contacts and warnings are not affected.
- Test haptic sensations. A list of every vibration. Double-tap one to feel it and hear its name.

Scanning and feedback

- Mode.
- Range, 0.5 to 5 metres.
- Cane beam width, 2 to 30 degrees.
- Head-height alerts, on or off.
- Depth confidence. "Normal" uses medium and high confidence LiDAR points. "Strict" is quieter but may miss things. "Sensitive" reacts to more, including noise.
- Vibration strength, 20 to 100 percent.
- Spoken distance, on or off, and how often to speak (every 1 to 10 seconds). Distances are spoken in metres, to the nearest half metre, or in centimetres under 1 metre. Lidanav only speaks when the distance changes, and repeats now and then. It uses your VoiceOver voice and speaking rate where iOS allows.
- Audio tones, on or off. A short tone plays with each Classic tap. Higher pitch means closer. The Classic double buzz has a low tone and the head-height alert has a high one.
- Safety information.

Lidanav also says "Drop-off", "Obstacle", "Step up", "Head height" and "No depth" when these first happen, even with spoken distance turned off.

## Battery and heat

LiDAR scanning uses a lot of power. Lidanav uses the lowest camera resolution. In Cane style it checks depth 50 times a second normally, so the tip should be felt in under 30 milliseconds. It slows down to 20 times a second in Low Power Mode or under 20 percent battery, and to 12 times a second when the phone gets hot or the battery is under 10 percent. Classic style uses 20, 12 and 8 times a second, as in 1.0. If the phone gets too hot, it pauses and tells you. It starts again by itself once the phone has cooled down.

## Known limits

- LiDAR can miss glass, mirrors, thin poles, wires and chains, and some very dark or shiny surfaces.
- Bright sunlight weakens LiDAR, so its range may be shorter outdoors.
- The LiDAR range is about 5 metres.
- It only senses where the phone points, and around the virtual cane tip.
- Low light doesn't stop LiDAR, but motion tracking gets worse. Lidanav says "Low light. Depth may be less reliable." if it stays dark.
- This version has not been tested on an iPhone. Please try the haptic test screen first, then try it alongside your cane, never instead of it.

## For developers

- `Lidanav/` is the iOS app, in SwiftUI. It uses ARKit for depth and the scene mesh, Core Haptics for vibration (including continuous events with dynamic parameter curves), and AVSpeechSynthesizer for speech.
- `LidanavCore/` is a Swift package with all the pure logic: depth sampling with confidence filtering, field-of-view maths, the virtual cane tip, surface roughness, cane-feel mapping, drop-off detection, head-height detection, speech throttling and power policy. It has no Apple-only dependencies, so its tests run on Linux or macOS: `cd LidanavCore && swift test`.
- `project.yml` is the XcodeGen spec. Run `xcodegen generate` to make `Lidanav.xcodeproj`.
- `.github/workflows/build-ipa.yml` and `codemagic.yaml` build an unsigned `Lidanav.ipa` in the cloud.

Bundle ID: `nz.charlie.lidanav`. Version 1.2, build 4.

## Licence

Lidanav is free software, licensed under the GNU General Public License, version 2 or (at your option) any later version (GPL-2.0-or-later). See COPYING. It contains no third-party code.

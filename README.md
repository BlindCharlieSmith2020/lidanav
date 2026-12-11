# Lidanav

Lidanav turns the LiDAR Scanner on an iPhone Pro into vibrations, like the tip of a mobility cane.

Version 1.5 extends the cane-tip surface feel with learnable mobility cues for cobblestones, ridged entrance matting, rubber flooring, sand, snow, bark or wood chips, metal grating, netting or mesh, and tactile paving, alongside rugs, carpet, tiles, gravel and planks. Cobblestones use a firm, irregular stone rumble with separated impacts; ridged matting uses a softer bed with close directional ridge clicks and a low along-ridge buzz; metal grating and tactile paving use deliberate crisp crossings; sand, snow, bark and rubber use different softer drag and impact patterns. The same cues are available on the iPhone and DualSense, and obstacle, step, drop-off and head-height warnings remain higher priority. Version 1.4 added cane-tip surface feel: ridges and thresholds, the direction of decking planks, and textures such as carpet, tiles and gravel. Version 1.3 added PlayStation 5 DualSense controller haptics: the cane feel can come through the controller, with left and right handles for direction and adaptive triggers. Version 1.2 added a spoken calibration phase. Version 1.1 added a full haptic cane. The virtual tip, about 1.2 metres ahead (you can set this to your own cane length), slides on the ground, clacks when it hits something, falls off a kerb with a thud, and bumps up a step. You can also switch back to Classic, which is the original 1.0 tap rhythm: the closer something is, the faster and stronger the taps.

Surface feedback is intentionally strong enough to be felt while the phone is held like a cane handle. The stronger gain applies to the continuous surface body, groove clicks and small ridge cues; obstacle, step, drop-off and head-height warnings remain separate and are not weakened or replaced.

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

## Surface feel (new in 1.4)

The virtual tip, one cane length ahead (Settings, Cane length, tip distance, 0.9 to 1.7 metres), now feels what it slides over, like a real cane tip.

- Ridges and thresholds: a crisp tick then a short low knock when the tip rides up onto something a little higher, such as a door threshold, a mat edge or a lip. A knock then a tick when it comes down off one. A single light tick when the surface changes without a height change, for example carpet to tiles. Bigger changes are still a step up (da-dum) or a drop-off (fall and thud), and those always win.
- Planks and decking: when you sweep across the planks you feel a click for each gap, faster when you sweep faster or the planks are narrower. When you sweep along the planks you feel a smooth continuous buzz instead. Walking forward over planks that run left to right also clicks. The plank direction is fixed to the room, so it stays right while you sweep.
- Tiles and pavers: a smooth, hard glide with a click at each grout line, both ways.
- Textures: smooth hard floors glide lightly; carpet and rugs are a soft, dull, fuzzy rumble; gritty concrete and asphalt crackle finely; grass and gravel are soft and uneven with sparse bumps.
- Cobblestones: a firmer, irregular stone rumble with separated rounded impacts, distinct from fine gravel.
- Ridged matting: a soft rubbery rumble, with close clicks across the ribs and a low continuous buzz when moving along them.
- Real-world surface families: rubber is a quiet resilient pulse; sand is dense fine granular drag; snow is muffled and yielding; bark is soft with irregular woody knocks; metal grating is firm and crisp; netting is a compliant crossed-strand buzz; tactile paving is an even raised-stud rhythm.
- On the DualSense the ticks and clicks come through the handle on the side of your sweep.

Settings, Surface feel: Surface textures, Ridges and thresholds, Ridge sensitivity, Plank and grout rhythm, Use the camera image too, and Speak surface names (off by default). Texture strength under Cane feel sets how strong all of these are.

Texture preview: Settings, Test haptic sensations and texture preview. Every surface pattern, including cobblestones, ridged matting, rubber, sand, snow, bark, metal grating, netting and tactile paving, is listed there with its name and a description. Double-tap one to feel about two seconds of a sweep.

### How accurate it is

- The iPhone LiDAR measures a few hundred points and ARKit fills in a 256 by 192 depth map. At the cane tip one depth pixel covers about a centimetre of floor and the noise is about a centimetre. So Lidanav can notice height ridges of roughly 1.5 to 3 centimetres (depending on Ridge sensitivity), but not a 5 millimetre lip.
- Plank gaps and grout lines are too fine for LiDAR. Lidanav finds them as evenly spaced lines in the camera image. Shadows, painted lines, stripy rugs and poor light can fool it, and it can miss planks in the dark. Planks wider than about 20 centimetres or tiles larger than about 20 centimetres may not be found.
- Carpet versus smooth floor comes from fine detail in the camera image plus LiDAR roughness. It is approximate.
- ARKit's mesh only says "floor", "wall", "seat" and so on, not the material. Lidanav uses it only to avoid naming a floor surface on furniture.
- Material names are haptic learning cues, not guaranteed material identification: LiDAR and camera texture can confuse visually similar surfaces. Safety warnings always take precedence.
- Nothing from the camera is recorded or sent anywhere. Everything runs on the phone.
- Surface feel is an addition to your cane, never a replacement.

Fixed in 1.4: on the DualSense, left and right were swapped while sweeping in 1.3.

## Using a DualSense (new in 1.3)

Lidanav can play the cane feel through a PlayStation 5 DualSense controller instead of, or as well as, the iPhone. The DualSense has two vibration motors in its handles, which can be finer than the phone's. Hold the controller like the handle of a cane, and keep the iPhone in your other hand or in a chest or waist holder, pointing at the floor.

### Pairing

1. On the controller, hold the PS button and the Create button (the small one left of the touchpad) together until the light bar flashes.
2. On the iPhone, open the Settings app, then Bluetooth, and choose "DualSense Wireless Controller" under Other Devices.
3. Open Lidanav. It says "DualSense connected", then the battery level, and then where the haptics will come from. You only pair once. After that, press the PS button to reconnect.

### Choosing the output

In Settings, under DualSense controller:

- Haptics output: iPhone, DualSense, or iPhone and DualSense. The default is DualSense. If no controller is connected, Lidanav uses the iPhone by itself, so you never lose the cane feel.
- DualSense status and a Read DualSense battery button.
- DualSense intensity, 20 to 150 percent. It is added to Vibration strength under Feedback.
- Left and right direction.
- Adaptive triggers.
- Light bar shows distance.

If the controller disconnects, goes flat or its vibration stops, Lidanav says "DualSense disconnected. Using iPhone vibration." and carries on from the phone straight away. When it reconnects, Lidanav says so and goes back. If the battery is low when you start, Lidanav tells you.

### How each feel plays on the controller

- Smooth floor, grass and gravel: a steady rumble in both handles. Smooth is nearly still. Grass swishes in and out. Gravel crackles, with grains that jump from handle to handle.
- Sweeping: as you sweep the phone left and right, the rumble moves smoothly towards the side you are sweeping to. The left handle is a little deeper and the right a little crisper.
- Obstacle clack: a sharp crack on the side where the tip hit, with a faint echo in the other handle, and a dull thump if it was straight ahead. Harder surfaces crack twice. Then a firm press in both handles while the cane rests on it.
- Step up: two taps in one handle, the second firmer, so it rises. It feels like "da-dum".
- Drop-off: the rumble stops, then a heavy thud in both handles, then a softer aftershock. It feels like a fall, and it is not a rising bump.
- Two-point touch tap: a crisp tap in the handle on the side where your sweep turned round.
- Head-height: left handle, then right handle, then both. Nothing else feels like it.
- No depth: a long soft fade in both handles.
- Classic style: the same taps and buzzes as before, in both handles.

### Adaptive triggers

When "Adaptive triggers" is on, only the right trigger (R2) is used:

- R2 gets stiffer as something gets closer. Nothing ahead, no resistance. Against an obstacle, it is at full resistance.
- At a drop-off it buzzes for half a second.
- On a step up it gives a short click.

The left trigger is never used. The triggers go back to normal when you stop scanning, leave the app, switch off the setting or the controller disconnects.

### The light bar

It goes green when it's clear, through amber, to red when something is close, purple at a drop-off and grey when there's no depth. It makes no difference to the vibration. You can turn it off in Settings, and your controller's own colour is put back when you stop.

### What to expect

The DualSense's vibration through iPhone is not the same as on a PS5 console. Apple only lets apps play haptic events with a strength and a sharpness on each handle. It does not let apps play audio-style waveforms, as PS5 games do. So expect a clear and well-shaped rumble, but not the detailed "feel of sand" you may know from PS5 games. The Haptic test screen plays each feel on the output you chose, so try it first. Use it alongside your cane, never instead of it.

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
- The DualSense feel in 1.3 has been built and unit-tested but not yet felt on real hardware, so the strengths and the trigger settings may need tuning.
- This version has not been tested on an iPhone. Please try the haptic test screen first, then try it alongside your cane, never instead of it.

## For developers

- `Lidanav/` is the iOS app, in SwiftUI. It uses ARKit for depth and the scene mesh, Core Haptics for vibration (including continuous events with dynamic parameter curves), and AVSpeechSynthesizer for speech.
- `LidanavCore/` is a Swift package with all the pure logic: depth sampling with confidence filtering, field-of-view maths, the virtual cane tip, surface roughness, cane-feel mapping, drop-off detection, head-height detection, speech throttling and power policy. It has no Apple-only dependencies, so its tests run on Linux or macOS: `cd LidanavCore && swift test`.
- The DualSense code uses only Apple's GameController framework (`GCDualSenseGamepad`, `GCDeviceHaptics`, `GCDualSenseAdaptiveTrigger`, `GCDeviceLight`, `GCDeviceBattery`) and Core Haptics. There is no Sony SDK. All the choices (output routing and fallback, which handle plays what, trigger effects, light colour, spoken messages) are in LidanavCore (`HapticRouting`, `PadHapticPlanner`, `PadTriggers`, `SweepTracker`) and are unit-tested without hardware. `Lidanav/Engine/DualSenseHaptics.swift` only plays what they return. See DUALSENSE-NOTES.md.
- 1.5 surface logic is all in LidanavCore: `FloorSurface` (floor patch around the tip, roughness, and a phase-folding search for evenly spaced lines), `CaneTexture` (world-fixed plank direction, cobble/ridged-mat classification, ridge detector, click rhythm, priority) and `SurfaceLibrary` (feel per surface and the preview scripts). The app only samples ARKit depth, the camera's luminance plane and the mesh classification, and plays what the core returns.
- `project.yml` is the XcodeGen spec. Run `xcodegen generate` to make `Lidanav.xcodeproj`.
- `.github/workflows/build-ipa.yml` and `codemagic.yaml` build an unsigned `Lidanav.ipa` in the cloud.

Bundle ID: `nz.charlie.lidanav`. Version 1.5, build 7.

## Licence

Lidanav is free software, licensed under the GNU General Public License, version 2 or (at your option) any later version (GPL-2.0-or-later). See COPYING. It contains no third-party code.

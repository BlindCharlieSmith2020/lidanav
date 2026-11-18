# Lidanav

Lidanav turns the LiDAR Scanner on an iPhone Pro into vibrations, like the tip of a mobility cane. Point the phone ahead. The closer something is, the faster and stronger the taps.

Lidanav is an experimental aid. Use it alongside your cane or guide dog, never instead of them.

Needs: an iPhone with a LiDAR Scanner (iPhone 12 Pro or later Pro models, including the iPhone 17 Pro), running iOS 17 or later.

For how to build and install it, see INSTALL.md.

## The screen

The screen is kept simple. From top to bottom:

1. Start or Stop. A very large button. Double-tap it to start or stop scanning.
2. Mode. Double-tap to go to the next mode, or swipe up or down on it with VoiceOver.
3. Range. Swipe up or down with VoiceOver to change it by a quarter of a metre, from 0.5 to 5 metres. Things farther away than the range are ignored.
4. Status. Says what Lidanav sees right now, for example "1.5 metres", "Clear", "Drop-off ahead" or "No depth".
5. Settings.

Shortcut: the VoiceOver Magic Tap (two-finger double-tap) starts or stops scanning from anywhere on the main screen.

While scanning, the screen stays awake. Lidanav stops if you lock the phone or leave the app, because iOS doesn't allow the camera to be used in the background.

## Modes

Cane mode
: A narrow beam straight ahead. Hold the phone upright, at chest height, with the back camera facing forward. Sweep it slowly left and right, the way you would sweep a cane. You can change the beam width in Settings, from 2 to 30 degrees. The default is 8 degrees.

Wide scan
: Reports the nearest thing anywhere in a wide area ahead. Good for open spaces and finding gaps, less precise than Cane mode.

Drop-off detection
: Tilt the phone down so it points at the ground about 1 to 3 metres ahead. Lidanav works out the height of the ground from the phone's tilt, and warns when the ground suddenly falls away, such as a kerb, a step down or the top of a staircase. If the phone isn't tilted down enough, Lidanav says "Tilt the phone down towards the ground ahead." Obstacles standing on the ground still give normal taps.

## Vibration patterns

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

- Mode.
- Range, 0.5 to 5 metres.
- Cane beam width, 2 to 30 degrees.
- Head-height alerts, on or off.
- Depth confidence. "Normal" uses medium and high confidence LiDAR points. "Strict" is quieter but may miss things. "Sensitive" reacts to more, including noise.
- Vibration strength, 20 to 100 percent.
- Spoken distance, on or off, and how often to speak (every 1 to 10 seconds). Distances are spoken in metres, to the nearest half metre, or in centimetres under 1 metre. Lidanav only speaks when the distance changes, and repeats now and then. It uses your VoiceOver voice and speaking rate where iOS allows.
- Audio tones, on or off. A short tone plays with each tap. Higher pitch means closer. The double buzz has a low tone and the head-height alert has a high one.
- Safety information.

Lidanav also says "Drop-off", "Head height" and "No depth" when these first happen, even with spoken distance turned off.

## Battery and heat

LiDAR scanning uses a lot of power. Lidanav uses the lowest camera resolution, and checks depth 20 times a second normally. It slows down to 12 times a second in Low Power Mode or under 20 percent battery, and to 8 times a second when the phone gets hot or the battery is under 10 percent. If the phone gets too hot, it pauses and tells you. It starts again by itself once the phone has cooled down.

## Known limits

- LiDAR can miss glass, mirrors, thin poles, wires and chains, and some very dark or shiny surfaces.
- Bright sunlight weakens LiDAR, so its range may be shorter outdoors.
- The LiDAR range is about 5 metres.
- It only senses where the phone points.
- Low light doesn't stop LiDAR, but motion tracking gets worse. Lidanav says "Low light. Depth may be less reliable." if it stays dark.

## For developers

- `Lidanav/` is the iOS app, in SwiftUI. It uses ARKit for depth, Core Haptics for vibration, and AVSpeechSynthesizer for speech.
- `LidanavCore/` is a Swift package with all the pure logic: depth sampling with confidence filtering, field-of-view maths, mapping distance to taps, drop-off detection, head-height detection, speech throttling and power policy. It has no Apple-only dependencies, so its tests run on Linux or macOS: `cd LidanavCore && swift test`.
- `project.yml` is the XcodeGen spec. Run `xcodegen generate` to make `Lidanav.xcodeproj`.
- `.github/workflows/build-ipa.yml` and `codemagic.yaml` build an unsigned `Lidanav.ipa` in the cloud.

Bundle ID: `nz.charlie.lidanav`.

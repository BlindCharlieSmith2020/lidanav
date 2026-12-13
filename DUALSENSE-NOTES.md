# DualSense notes (Lidanav 1.3)

## What iOS gives an app

Only Apple's public GameController and Core Haptics frameworks are used.

- `GCController.haptics` (`GCDeviceHaptics`) lists `supportedLocalities`, and `createEngine(withLocality:)` returns a `CHHapticEngine` for one locality. The localities Apple defines are default, all, handles, leftHandle, rightHandle, triggers, leftTrigger and rightTrigger. A DualSense is expected to offer the handle ones. Lidanav checks `supportedLocalities` and falls back to one combined engine if separate handles aren't offered (direction is then lost, the cane feel stays).
- The engines play Core Haptics haptic events: transient and continuous, with intensity and sharpness, parameter curves and dynamic parameters. Apple's own example for `createEngine` suggests using the left handle as a "woofer" and the right as a "tweeter". Apple documents no way to send an audio waveform as haptics to the controller, which is what PS5 games do through Sony's interface. Lidanav doesn't use Core Haptics audio events on the controller (`playsHapticsOnly` is set).
- Apple doesn't say how the actuators are driven underneath, so what the controller really does with intensity and sharpness can only be learned by feeling it. Third-party notes say a very short buzz on a DualSense feels softer than a longer one, so the one-shot patterns pair each sharp transient with a short continuous ring of 30 to 120 milliseconds.
- Adaptive triggers: `GCDualSenseGamepad.leftTrigger` and `rightTrigger` are `GCDualSenseAdaptiveTrigger`. Modes: off, feedback (start position, strength), weapon (start, end, strength), vibration (start, amplitude, frequency), and slope feedback. Lidanav uses feedback, weapon and vibration on R2 only.
- `GCDeviceLight` sets the light bar colour. `GCDeviceBattery` gives battery level and state.
- Core Haptics' sharpness dynamic parameter is additive (-1 to 1), and the intensity one is a multiplier (0 to 1). The DualSense rumble player sits at sharpness 0.5 and sends sharpness minus 0.5.

## Design

| Cane event | Controller |
| --- | --- |
| Smooth floor | Quiet steady rumble with a slight roll, panned to the sweep side |
| Grass | Swishing rumble (intensity and sharpness swell), panned |
| Gravel | Noisy rumble plus uneven grains alternating left and right, panned |
| Obstacle clack | Transient and short ring on the hit side, faint echo on the far handle, double strike if hard |
| Resting on obstacle | Firm steady rumble, a bit more on the hit side |
| Drop-off | Rumble stops, heavy thud on both, aftershock. R2 buzzes for 0.5 seconds |
| Step up | Two rising taps on the sweep side. R2 clicks (weapon mode) for 0.35 seconds |
| Sweep tap | Transient on the side where the sweep reversed |
| Head height | Left, right, both |
| No depth | Long, clear fade on both |
| Distance to obstacle | R2 resistance 0.15 to 1.0, light bar green to red |

Direction comes from `SweepTracker`, which follows the phone's yaw rate and relaxes to the middle. The phone can't tell which way is straight ahead, so "left" means left of where you have been sweeping. The cane tip is always along the camera's direction, so an obstacle off to the side of the phone's heading can't be told apart.

Trigger changes are sent at most about 12 times a second, and only when they change, because every change is a Bluetooth message that shares the link with the vibration. Handle intensity updates go out at most about 60 times a second per handle.

## Things to check on real hardware

- Whether the handle strengths feel right at 100 percent, and whether short transients are felt as well as longer rings.
- Whether the left and right handles feel different enough for direction.
- Whether `GCHapticDurationInfinite` plays continuously. If a controller refuses it, the code falls back to a looping 30 second event.
- How the trigger resistance and vibration feel, and whether the update limit is smooth enough.
- Recovery after an interruption (a call, Siri, a Bluetooth dropout).
- Latency over Bluetooth.

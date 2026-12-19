# Rainbow Music Pegasus Firmware

ESP-IDF firmware for the Rainbow Music Pegasus board.  It samples the
microphone, runs an FFT, and drives the WS2812B LEDs in the wings with the
result.

## Requirements

- [ESP-IDF](https://docs.espressif.com/projects/esp-idf/en/latest/esp32c3/get-started/)
  v5.x (the project was created with v5.5.1)
- Target: ESP32-C3 only.  Other targets fail to build: the original ESP32
  can't read the mic's ADC in DMA mode, and other models are untested.
- [esp-dsp](https://components.espressif.com/components/espressif/esp-dsp),
  fetched automatically by the IDF Component Manager

## Building and flashing

```sh
. $IDF_PATH/export.sh          # load the ESP-IDF environment
cd firmware
idf.py set-target esp32c3      # only needed the first time
idf.py build
idf.py -p <PORT> flash monitor
```

`<PORT>` is the board's USB serial device, e.g. `/dev/cu.usbmodem*` on macOS
or `/dev/ttyACM0` on Linux.  Exit the monitor with `Ctrl-]`.

## Unit tests

The unit tests in [`test/`](test/) run on your computer, not the board, so
they need only a C compiler and CMake 3.20 or later, not ESP-IDF or hardware.
They use the [Unity](https://github.com/ThrowTheSwitch/Unity) test framework,
which CMake downloads the first time.

```sh
cd firmware
cmake -S test -B test/build
cmake --build test/build
ctest --test-dir test/build --output-on-failure
```

Each `test/test_<module>.c` tests `main/<module>.c`.  The ESP-IDF calls the
firmware makes (GPIO, SPI, ADC, RMT, timer) go to the fakes in `test/fakes/`
instead.  A test uses them to set what the hardware reports, such as jumper
levels, ADC samples or the time, and to check what the firmware sent, such as
digipot wiper codes or LED bytes.  Run one test program, e.g.
`test/build/test_mic`, to see each of its tests by name.

The tests are built with AddressSanitizer and UndefinedBehaviorSanitizer, so
an out-of-bounds access fails a test instead of silently corrupting memory as
it would on the ESP32-C3.  Pass `-DSANITIZE=OFF` to CMake if your compiler
doesn't support them.

## How it works

1. **Configure** (`config.c`): read jumpers JP5–JP7 to decide how many LEDs
   are fitted, and pick the FFT size and sample rate from that and the
   [LED pattern](#led-patterns).
2. **Battery** (`battery.c`): take a first battery reading while the LEDs
   are still dark.
3. **Settle** (`main.c`): for 3 seconds a white "scanning" animation runs
   on the wings while the mic sensitivity and the background floor adjust to
   the room.
4. **Light show** (`main.c`, `leds.c`): forever, read the next half frame of
   mic samples and, with the half before it, remove DC, apply a Blackman
   window and FFT, adjust the mic sensitivity, learn each
   bin's background floor and keep only the sound well above it, apply a
   peak-and-decay filter, and send the bins to the LEDs.  Every 10 seconds,
   check the battery.

The ADC samples the mic in continuous (DMA) mode, at a rate set by the LED
count (see [Frequency range](#frequency-range)), so the sample timing is set
by hardware, not software delays, and other tasks such Bluetooth can't disturb
it.

Each frame overlaps the one before by half, so the LEDs update every half
frame: in pattern A every 3.2 ms with 10 LEDs, up to 7.7 ms with 24, and in
patterns B and C twice that.  Updating only once a frame sampled a held
note's level too slowly to follow quick changes in it, such as close partials
beating, and turned them into a slow flutter.

The driver hands over half a frame at a time and keeps only the newest: if
the FFT and LED update fall behind, older halves are dropped, so the lights
never lag the sound by more than a frame.  After a dropped half, the half kept
from the last frame no longer leads straight into the next, so the next frame
is read whole.

## LED count jumpers

The board supports 10 to 24 LEDs.  Closing a jumper pulls its GPIO low and
adds LEDs on top of the base 10:

| Jumper | GPIO | Adds |
|--------|------|------|
| JP7    | 7    | +2   |
| JP6    | 6    | +4   |
| JP5    | 5    | +8   |

The total is capped at 24.  The FFT size follows the LED count: in pattern
A, 64 samples for up to 10 LEDs, 128 for up to 16, and 256 above that.
Patterns B and C use twice those sizes, 128, 256 and 512.

## LED patterns

The strip alternates between the wings: even LEDs (0, 2, 4, ...) are on the
right wing and odd ones on the left, so each pair of LEDs is the same place
on both wings, and LEDs 0 and 1 are nearest the ESP32.  Each of an LED's red,
green and blue channels shows how loud one FFT bin is.  `CONFIG_LEDS_PATTERN`
in [`main/config.h`](main/config.h) picks which bin each channel shows, at
compile time.  The default is C.

- **A**: each pair shows three bins.  The right LED shows them as green, red
  and blue, and the left LED with the channels rotated, as blue, green and
  red.  So the two wings are equally bright but differently coloured.  A tone
  in one bin is red, green or blue, a tone spread over two bins yellow, cyan
  or magenta, and a broad sound white.
- **B**: each channel shows its own bin, six per pair, lowest first: the
  right then the left LED's red, then their green, then their blue.  So each
  pair runs from red to blue, and the wings show alternate bins.
- **C**: each channel shows its own bin.  The lowest third of the bins light
  every LED's red in strip order, the middle third their green, and the top
  third their blue.  So each colour shows a third of the range along the
  wings: at the default top frequency, 0 to 781 Hz is red, 781 to 1563 Hz
  green, and 1563 to 2344 Hz blue.

So patterns B and C show twice as many bins as A, three per LED rather than
three per pair.  With 24 LEDs, the first pair shows:

| Pattern | Bins shown | LED 0 (right) red, green, blue | LED 1 (left) red, green, blue |
|---------|------------|--------------------------------|-------------------------------|
| A       | 36         | bins 1, 0, 2                   | bins 2, 1, 0                  |
| B       | 72         | bins 0, 2, 4                   | bins 1, 3, 5                  |
| C       | 72         | bins 0, 24, 48                 | bins 1, 25, 49                |

## Frequency range

Every board and pattern shows the same range, from 0 Hz up to
`CONFIG_LEDS_TOP_FREQ_HZ` (2344 Hz) in [`main/config.h`](main/config.h).  It's
shared equally between the bins the LEDs show, so more LEDs, and patterns B
and C, show it in finer steps.

The LEDs show the lowest LEDs * 3 / 2 bins in pattern A, and the lowest
LEDs * 3 in patterns B and C.  A bin is the sample rate divided by the FFT size
wide, so `config_init()` picks the sample rate that makes those bins end at the
top frequency:

    sample rate = FFT size * top frequency / bins shown

Patterns B and C show twice as many bins with twice the FFT size, so they
sample at the same rate as A.  Their bins are half as wide, but each frame
takes twice as long to sample, so the LEDs update half as often, every half
frame.

| LEDs | Sample rate | FFT size (A / B, C) | Bin width (A / B, C) | Frame (A / B, C) |
|------|-------------|---------------------|----------------------|------------------|
| 10   | 10.0 kHz    | 64 / 128            | 156 / 78 Hz          | 6.4 / 12.8 ms    |
| 12   | 16.7 kHz    | 128 / 256           | 130 / 65 Hz          | 7.7 / 15.4 ms    |
| 14   | 14.3 kHz    | 128 / 256           | 112 / 56 Hz          | 9.0 / 17.9 ms    |
| 16   | 12.5 kHz    | 128 / 256           | 98 / 49 Hz           | 10.2 / 20.5 ms   |
| 18   | 22.2 kHz    | 256 / 512           | 87 / 43 Hz           | 11.5 / 23.0 ms   |
| 20   | 20.0 kHz    | 256 / 512           | 78 / 39 Hz           | 12.8 / 25.6 ms   |
| 22   | 18.2 kHz    | 256 / 512           | 71 / 36 Hz           | 14.1 / 28.2 ms   |
| 24   | 16.7 kHz    | 256 / 512           | 65 / 33 Hz           | 15.4 / 30.7 ms   |

The sample rate is always more than four times the top frequency.  Sound
above half the sample rate folds back onto lower bins, and the mic's
anti-aliasing filters (R17 and C41 at 4.8 kHz, R9 and C38 at 10.6 kHz) cut
cymbals and other treble near 10 kHz by only about 10 dB.  A faster rate
folds back only higher sound, which the filters cut more.

Raise the top frequency to show more of the treble, or lower it to show more
detail in the bass.  Much above 4 kHz, the anti-aliasing filter dims the
highest LEDs.  The ADC can't sample faster than 83.3 kHz, which an 18-LED
board reaches at a top frequency of about 8.8 kHz.  The unit tests fail if any
board would need a rate outside the ADC's range.

## Pin map (ESP32-C3)

All pins are defined in [`main/config.h`](main/config.h).

| Function                    | GPIO | Direction |
|-----------------------------|------|-----------|
| Battery (ADC1 channel 0)    | 0    | Input     |
| Button                      | 1    | Input     |
| WS2812B data                | 3    | Output    |
| Microphone (ADC1 channel 4) | 4    | Input     |
| LED-count jumpers           | 5, 6, 7 | Input  |
| ESP32 Bootloader mode       | 9    | Input     |
| Digipot MOSI                | 10   | Output    |
| Digipot CS                  | 18   | Output    |
| Digipot CLK                 | 19   | Output    |
| Serial RXD / Code Upload    | 20   | Input     |
| Serial TXD / Activity Log   | 21   | Output    |    

## Source layout

| File                  | Purpose |
|-----------------------|---------|
| `main.c`              | Startup and the main sample → FFT → LED loop |
| `config.c/h`          | Pin assignments, jumper-based LED count, LED pattern, FFT size, sample rate and top frequency |
| `mic.c/h`             | Continuous (DMA) sampling of the microphone, with ADC calibration, and automatic mic sensitivity |
| `battery.c/h`         | Battery voltage readings, smoothing, and the low-battery decision |
| `fft.c/h`             | Fixed-point FFT of each frame: DC removal, Blackman window, FFT and bin levels in mV.  The ESP32-C3 has no FPU, so integer maths is much faster |
| `leds.c/h`            | WS2812B output over RMT in each LED pattern, startup scanning animation, low-battery blink |
| `led_strip_encoder.c/h` | RMT encoder for WS2812B (from the ESP-IDF examples) |
| `digipot.c/h`         | SPI driver for the MCP41050 digital potentiometer |

## Mic sensitivity

The MCP41050's B–W resistance is the feedback resistor of the second op-amp
stage (U2B), so the preamp gain is proportional to it.  Wiper code 00h is at
terminal B, so a higher wiper code means higher gain.  `mic.c` uses the
wiper code (0 to 255) directly as the sensitivity.

After every frame's FFT, `main.c` looks at the loudest bin the LEDs show and
tells `mic_sensitivity_update()` whether the frame was too loud or too quiet:

- If the loudest bin stays at full scale (`FFT_FULL_SCALE_MV`), or the samples
  keep clipping near the ADC rails, for 50 ms, the sensitivity drops by a quarter (about
  -2.5 dB).
- If the loudest bin stays under a quarter of full scale for 200 ms, the
  sensitivity rises by an eighth (about +1 dB).

The steps repeat while the condition lasts, so after moving to a louder or
quieter room the lights recover within a few seconds.

Each FFT bin is converted to millivolts at the ADC, so the LEDs behave the same
whatever the frame size.  Bins under `FFT_NOISE_FLOOR_MV` in `main.c` are
always dark.  The quietest sound that shows lights its LED at half brightness
(`LED_MIN_BRIGHTNESS`), and the LED reaches full brightness half of the way
(`LED_FULL_AT`) from there to `FFT_FULL_SCALE_MV`.  Lower `LED_FULL_AT` to make
full brightness easier to reach.  Once the sound stops, the LED fades out from
there to dark.  Raising full scale makes the sensitivity settle higher, using more of the
ADC's range, as long as the signal doesn't clip.  The clipping limits and hold
times are `#define`s at the top of `mic.c`.

## Background sound

To show music over a noisy room, such as a crowd talking, `main.c` learns the
level of each FFT bin's background sound, its floor, and lights a bin only
once it's 12 dB (4 times) over that.  The floor is learned all the time,
and follows a crowd as it grows or thins.

- While a bin is louder than its floor, the floor rises by 1 dB a second.
  While it's quieter, the floor falls by 3 dB a second.  So the floor settles
  where the bin is quieter than it a quarter of the time.
- A crowd never goes quiet, so the floor sits on it.  Beats are loud for much
  less than three quarters of the time, so the floor stays under them and
  they stand out.
- Noise in a bin jumps around from frame to frame, and gets 12 dB over its
  quietest quarter in 1 to 2% of frames.  So a steady crowd still lights an
  LED now and then, at half brightness or more.
- Anything that doesn't change is learned too, so a note held 20 dB over the
  threshold fades out in about 20 seconds.  The light show follows beats and
  changes more than steady sound.
- A bin's brightness runs from half at its threshold to full half of the way
  from there to full scale, so music over a noisy room can still reach full
  brightness.
- In a quiet room the floor falls until the threshold is `FFT_NOISE_FLOOR_MV`,
  and stops there, so hiss stays dark and a new crowd is learned from there.
- During the 3-second settling period the floor learns 15 times faster, so it
  can climb 45 dB and the light show starts with the room already learned.
- When the mic sensitivity changes, `mic_sensitivity_update()` returns the
  change in gain, and the floor is scaled by it to stay in step with the
  sound.

Music has to be louder than the crowd, at least on its beats, to show: with
one microphone, sound no louder than the crowd can't be told apart from it.
Someone talking right next to the pegasus isn't learned either, because
speech has pauses.

The rates, margin and speed-up are the `FLOOR_` `#define`s at the top of
`main.c`.

## Battery level

R12 and R13 (100k each) halve the battery voltage at GPIO 0, so a full 4.2 V
battery reads 2.1 V.  `battery.c` averages 16 oneshot ADC readings and
doubles the result.

The mic and the battery are both on ADC1, which can sample continuously or
take oneshot readings but not both at once.  So `main.c` takes the first
reading at power-on, before the mic starts.  After that, every 10 seconds it
pauses the mic (`mic_pause()`), reads the battery and resumes the mic
(`mic_resume()`).  Resuming drops what the ADC recorded before the pause, and
the next frame is read whole, so this delays the next update by up to a frame
(15.4 ms in pattern A, 30.7 ms in B and C).

The voltage dips with the music as the LEDs draw current, so readings are
smoothed.  The smoothed voltage moves about two thirds of the way to a new
reading over 30 seconds.  The first reading is taken as is, because the LEDs
are still dark.  The battery is low once the smoothed voltage is under
3.6 V.  It stays low until the voltage is back over 3.7 V, so the warning
doesn't flicker on and off around 3.6 V.  The LEDs and ESP32-C3 run from a
3.3 V regulator, which starts to drop out with the battery under about 3.4 V.

While the battery is low, the first LED in each wing (the first pair on the
strip, nearest the ESP32) blinks red for a quarter of a second every 3
seconds.  It shows the music the rest of the time, and the other LEDs aren't
affected.  In pattern A the light show can't make both LEDs of a pair pure
red, so the blink can't be mistaken for music.  In patterns B and C it can,
when bass lights only the lowest two bins.

What GPIO 0 measures depends on the board:

- **v1.1**: the divider is wired straight to the battery, so it always reads
  the battery, even while USB charges it.  The warning stops once charging
  brings the battery back over 3.7 V.
- **v1.2**: the divider is after the power switch, so it doesn't drain the
  battery while the switch is off.  While USB is plugged in it reads the USB
  supply, about 4.6 V after D25, instead of the battery.  The warning stops at
  the next check after USB is plugged in.

The thresholds, smoothing time and number of samples are `#define`s at the
top of `battery.c`.  The check interval is in `main.c`, and the blink's
timing and brightness are in `leds.c`.

## Logs

Useful messages appear in the serial monitor:

- `config`: which jumpers are closed, the LED count, the LED pattern and how
  many bins it shows, the FFT size and the sample rate
- `battery`: each reading, e.g. `3712 mV, smoothed 3698 mV`, and when the
  battery becomes low or stops being low
- `main`: start and finish of the 3-second settling period, and each second,
  how many of the shown bins' background floors went up or down by more than
  0.5 dB, e.g. `adjusted the floor up on 3 bins and down on 1, of 15`.  Gain
  changes aren't counted, since `mic` logs those.  In a steady room most bins
  stay put; when a crowd grows or a note is held, they go up.
- `main`, each second of the light show: how many frames it processed, how
  long each lasts and how far apart they are (half a frame), how many halves
  of a frame the mic dropped because the frame before was still being
  processed, and how long a frame took to process, on average and at most.  The average is split into steps: reading the samples (converting them
  to mV, not waiting for them), the window (with removing DC), the FFT, the
  magnitudes, and the rest (the floor, the colours, sending them to the LEDs,
  the battery check and logging).  The light show keeps up while a frame takes
  less time to process than half a frame takes to record.  Once it doesn't,
  the mic drops halves of frames, and the LEDs miss that sound.
- `mic`: each sensitivity change, e.g. `too quiet, sensitivity 128 -> 144`

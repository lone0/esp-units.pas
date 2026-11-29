# `units/imuattitude/` — the IMU component (tilt angles, chip-agnostic core)

A self-contained unit group (same shape as `units/freertos-fpc/`): a
chip-agnostic L2 core, one L1 binding + one L2 backend per supported
chip, and a board contract carried by the SDK projects' BMGR yaml.

| file | layer | role |
|---|---|---|
| `imuattitude.pas` | L2 core | boot-pose baseline protocol + the two tilt formulas. No I/O, no chip, no board |
| `c_bmi270.pas` | L1 | espressif/bmi270_sensor header shadow (prebuilt archive, app `--lib`) |
| `bmi270imu.pas` | L2 backend | BMI270 open/config/read; mirror of the Mosaico `imu` declaration |
| `c_qmi8658.pas` | L1 | waveshare/qmi8658 header shadow (archive resolves via `{$linklib ...,static}` from the SDK build tree) |
| `qmi8658imu.pas` | L2 backend | QMI8658 open/config/read + z normalization; mirror of the 3.5C `imu` declaration |

## Board contract

Each board's BMGR `board_devices.yaml` declares a custom device named
`imu` (name = the role, `chip` = the driver) with the board facts the
backends read:

```yaml
  - name: imu
    chip: qmi8658            # or bmi270_sensor
    type: custom
    init_skip: true          # declaration only; the backend drives the chip
    dependencies:
      waveshare/qmi8658: "^2.0.2"
    config:
      address: 0x6b          # the strap fact BMGR carries, apps don't
      z_inverted: true       # optional: chip reads +Z INTO the screen
    peripherals:
      - name: i2c_master
```

The backends mirror their anchor's generated
`dev_custom_imu_config_t` (`gen_bmgr_codes/gen_board_device_custom.h`)
- re-verify that mirror after any board yaml change.

## Consumer contract

- `TImuTilt` (exported by each backend) has the same shape everywhere:
  `imu` (handle, nil = not opened), `att.ax0` (boot-pose baseline),
  `Start` (no arguments - the board declaration supplies everything),
  `Read(out rollDeg, tiltDeg)`.
- Pick the backend in the `uses` clause; the rest of the program is
  identical across boards. The variant define comes from the build
  command (`-dVARIANT_WAVESHARE`), not from the source.
- `Start` failing = no declaration / no bus / no chip; the handle
  stays nil and the app runs its own fallback.
- **Test vehicle**: `examples/landscape/` is the acceptance test for
  this whole group - it must run correctly on every board a backend
  serves (Mosaico = BMI270 regression, Waveshare 3.5C = QMI8658). No
  other test program exists or should exist for it.

## Adaptation recipes

- **A new board with a known chip**: add the `imu` declaration to that
  board's yaml (or a BMGR amend), pick the backend in the app's uses /
  build define, pass the chip archive on the `--lib` line (only
  bmi270_sensor needs it - qmi8658 resolves via `{$linklib}`).
- **A new chip**: write the L1 binding of its C driver (or reuse one
  from the registry), add a `TImuTilt` backend over the
  `imuattitude` core (Start = BMGR declaration -> bus -> chip config ->
  `att.Calibrate`; Read = chip read in g -> baseline-relative ax ->
  `TiltAngles`), and validate through landscape on that board.

## Facts worth keeping

- QMI8658 runs 125 Hz (ODR $06), BMI270 100 Hz - the closest steps to
  the shared slow-signal contract; the ctrl consumers poll at 3 Hz.
- The 3.5C QMI8658 reads +Z into the screen; `z_inverted: true`
  normalizes it in the backend so "flat = 0 deg" holds on both boards.
- The QMI binding surface is the accelerometer path only; the vendor
  header's `read_accel_mg`/`_mps2`/gyro-unit variants are declared but
  NOT defined in the shipped archive (nm) - binding them would not link.
- FPC registers a unit `{$linklib}` archive only with the `,static`
  suffix (bare form silently links nothing - observed 2026-11-28 on
  the landscape Waveshare link).

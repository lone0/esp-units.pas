{ imuattitude - Pascal-native tilt-angle core (L2), chip-agnostic:
  the boot-pose baseline protocol and the two tilt formulas. No I/O,
  no chip, no board here - the per-chip backends (bmi270imu /
  qmi8658imu) open their sensor and feed this unit.

  Semantics (the API contract - read before deciding to "fix" either
  formula; both shapes were paid for on hardware):

    ax0      lateral baseline (g) sampled by Calibrate: the average of
             16 ax readings in whatever pose the board rested at power-
             on. Subtracting it removes both the chip's zero-g offset
             and whatever the resting surface tilts - so "however you
             prop it at power-on IS centered".

    TiltAngles(ax, ay, az, ...) expects ax RELATIVE to that baseline
    (ay/az absolute) and returns:

    rollDeg  lateral lean, RELATIVE TO THE POSE THE BOARD WAS IN AT
             CALIBRATE TIME.
    tiltDeg  ABSOLUTE angle from gravity: 0 = lying flat (screen up),
             90 = vertical. NOT calibrated - "flat" and "vertical" are
             gravity-defined absolutes, not pose-relative.

    The roll formula atan2(ax, sqrt(ay^2+az^2)) keeps the denominator
    positive for ANY orientation. atan2(ax, az) - the "obvious" form -
    blows up to +-180 deg whenever az < 0 (board face-down or propped
    past vertical): a stationary board then steered at full rate.

  Measurement config contract: accelerometer only, +-4G, the ODR each
  backend picks (BMI270 100 Hz / QMI8658 125 Hz - the closest steps to
  the same slow-signal contract); thresholds built on these angles are
  tuned against that range.

  Honest boundary: this unit provides roll+pitch ONLY (accelerometer).
  Yaw needs gyro/magnetometer fusion and is NOT provided - no promises,
  no stubs. A new chip means a new L1 binding plus a backend unit (see
  the directory README for the adaptation recipe); the semantics here
  are chip-agnostic by construction.

  Lifecycle: none by design. Firmware-style apps create at boot and
  use forever; a backend's Start failure just leaves its handle nil
  and Read returns false - the caller decides its own fallback (an
  app-level wander simulation, a safe halt, ...).

  Calibrate paces with vTaskDelay(10) - "ms == ticks", which holds at
  the anchors' FREERTOS_HZ=1000. }

unit imuattitude;

{$mode objfpc}{$H+}
{$modeswitch advancedrecords}

interface

type
  { one accelerometer read in g, provided by a backend around its own
    chip handle; false = read failed (this sample is skipped by
    Calibrate but still counts in the divisor) }
  TReadG = function(handle: pointer; out ax, ay, az: double): boolean;

  TImuAttitude = record
    ax0: double;               { lateral baseline (g): the boot pose }
    procedure Calibrate(handle: pointer; ReadG: TReadG);
      { 16 samples, 10 ms apart, average of ax -> ax0. Run right after
        the backend brought the sensor up, with the board at rest in
        its boot pose. }
  end;

{ the two formulas over a baseline-relative ax (see the header) }
procedure TiltAngles(ax, ay, az: double; out rollDeg, tiltDeg: double);

implementation

uses
  Math;   { arctan2 }

{ FreeRTOS pacing for Calibrate (ms == ticks at FREERTOS_HZ=1000).
  longword: the core stays free of c_bmgr's scalar aliases }
procedure vTaskDelay(ticks: longword); cdecl; external;

procedure TImuAttitude.Calibrate(handle: pointer; ReadG: TReadG);
var
  k: integer;
  ax, ay, az: double;
begin
  ax0 := 0;
  { lateral baseline: however the board rests at power-on IS centered }
  for k := 1 to 16 do
  begin
    if ReadG(handle, ax, ay, az) then
      ax0 := ax0 + ax;
    vTaskDelay(10)
  end;
  ax0 := ax0 / 16
end;

procedure TiltAngles(ax, ay, az: double; out rollDeg, tiltDeg: double);
begin
  { see the header: denominator must stay positive for any orientation }
  rollDeg := arctan2(ax, sqrt(ay*ay + az*az)) * 180 / pi;
  tiltDeg := arctan2(sqrt(ax*ax + ay*ay), az) * 180 / pi
end;

end.

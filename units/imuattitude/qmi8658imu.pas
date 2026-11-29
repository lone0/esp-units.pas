{ qmi8658imu - the QMI8658 tilt backend (L2) over the imuattitude core,
  on the vendor waveshare/qmi8658 C component (c_qmi8658 L1 binding).

  Board contract: the SDK project's BMGR board yaml declares a custom
  device named `imu` (chip = qmi8658) carrying `address`, optional
  `z_inverted`, hanging off the i2c_master peripheral. Start reads that
  declaration - the app passes nothing.

  Mount fact as data: `z_inverted: true` (this 3.5C mounting reads +Z
  INTO the screen - raw stream 178.8 deg at rest, 2026-11-14) makes
  Start set z_flip = -1 so Read normalizes to screen-up = +1 g. ay
  flips with the same rotation but only feeds magnitude terms - the
  sign is left alone, same as the hardware-verified branch code.

  Register parity with the hardware-verified dev/fthreads-writeln
  register-level driver: same final CTRL1 = 0x60, CTRL2 = (4G shl 4) or
  125 Hz, CTRL7 = accel-only, lsb_div = 8192. The C component's init
  brings the chip up with its own defaults (accel 8G/1000 Hz + gyro on)
  before our re-config - the gyro ends disabled via CTRL7 either way.

  Uses: c_bmgr (device config + bus handle), imuattitude (core),
  c_qmi8658 (L1). The component archive resolves through c_qmi8658's
  {$linklib} from the SDK build tree - no --lib entry needed. Boards
  without this chip in their yaml: Start fails, imu stays nil. }

unit qmi8658imu;

{$mode objfpc}{$H+}
{$modeswitch advancedrecords}

interface

uses
  c_bmgr, imuattitude,
  c_qmi8658;             { Tqmi8658Dev lives in this record's interface }

type
  { mirror of the generated dev_custom_imu_config_t on the Waveshare
    3.5C anchor (gen_bmgr_codes/gen_board_device_custom.h): the yaml
    config is `address` + `z_inverted`. Re-verify against the generated
    header after any board yaml change. }
  TDevImuConfig = record
    name, dtype, chip: PChar;
    address: cint8;
    z_inverted: cbool;
    peripheral_count: cuint8;
    peripheral_name: PChar;
  end;
  PDevImuConfig = ^TDevImuConfig;

  TImuTilt = record
    imu: pointer;              { = @dev once Start succeeded; nil before }
    att: TImuAttitude;         { boot-pose baseline + the two formulas }
    z_flip: single;            { +1 = screen-up reads +Z; -1 = inverted }
    dev: Tqmi8658Dev;          { the C component's caller-owned state }
    function Start: boolean;
      { open the sensor declared by the board's `imu` device, accel
        +-4G/125 Hz, accel-only, boot-pose baseline (zFlip applied).
        False = no declaration / no bus / WHO_AM_I NACK (imu = nil). }
    function Read(out rollDeg, tiltDeg: double): boolean;
      { one I2C read + the two formulas. False = read failed (values
        undefined); retry on the next call. }
  end;

implementation

{ the accel read the core's Calibrate paces over; the C component
  outputs milli-g (qmi8658.h's QMI8658_* constants travel via c_qmi8658) }
function QmiReadG(handle: pointer; out ax, ay, az: double): boolean;
var
  x, y, z: single;
begin
  Result := (handle <> nil) and
            (qmi8658_read_accel(PQmi8658Dev(handle), x, y, z) = ESP_OK);
  if Result then
  begin
    ax := x / 1000;
    ay := y / 1000
    { az is applied per-sample in Read: Calibrate only uses ax }
  end
end;

function TImuTilt.Start: boolean;
var
  cfgp: PDevImuConfig;
  bus: pointer;
begin
  Result := false;
  imu := nil;
  if esp_board_manager_get_device_config('imu', pointer(@cfgp)) <> ESP_OK then
    exit;
  if (esp_board_manager_get_periph_handle(cfgp^.peripheral_name, @bus) <> ESP_OK)
     or (bus = nil) then
    exit;
  if qmi8658_init(@dev, bus, cuint8(cfgp^.address)) <> ESP_OK then
    exit;
  { +-4G and the 125 Hz step - the closest to the shared slow-signal
    contract (BMI270's backend runs 100 Hz); accel only }
  if (qmi8658_set_accel_range(@dev, QMI8658_ACCEL_RANGE_4G) <> ESP_OK) or
     (qmi8658_set_accel_odr(@dev, QMI8658_ACCEL_ODR_125HZ) <> ESP_OK) or
     (qmi8658_enable_sensors(@dev, QMI8658_ENABLE_ACCEL) <> ESP_OK) then
    exit;

  if cfgp^.z_inverted then
    z_flip := -1.0
  else
    z_flip := 1.0;
  imu := @dev;
  att.Calibrate(@dev, @QmiReadG);
  Result := true
end;

function TImuTilt.Read(out rollDeg, tiltDeg: double): boolean;
var
  x, y, z: single;
  ax, ay, az: double;
begin
  Result := false;
  rollDeg := 0;
  tiltDeg := 0;
  if (imu = nil) or
     (qmi8658_read_accel(@dev, x, y, z) <> ESP_OK) then
    exit;
  ax := x / 1000 - att.ax0;            { the L1 outputs milli-g }
  ay := y / 1000;
  az := z_flip * z / 1000;             { mount normalization (see header) }
  TiltAngles(ax, ay, az, rollDeg, tiltDeg);
  Result := true
end;

end.

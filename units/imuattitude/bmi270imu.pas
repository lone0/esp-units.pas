{ bmi270imu - the BMI270 tilt backend (L2) over the imuattitude core.

  Board contract: the SDK project's BMGR board yaml declares a custom
  device named `imu` (chip = bmi270_sensor) carrying `address` and
  hanging off the i2c_master peripheral. Start reads that declaration -
  the app passes nothing.

  Open path: today's imuattitude.InitBmi270, carried over line for line
  (create on the BMGR bus, accel +-4G/100 Hz, enable, boot-pose
  baseline) - only the address now comes from the `imu` declaration
  instead of the caller. Read = one chip read + TiltAngles.

  Uses: c_bmgr (device config + bus handle), imuattitude (core), c_bmi270
  (L1 binding). Link the precompiled component archive - see c_bmi270.pas
  for the path. Boards without this chip in their yaml: Start fails,
  imu stays nil (the caller runs its own fallback). }

unit bmi270imu;

{$mode objfpc}{$H+}
{$modeswitch advancedrecords}

interface

uses
  c_bmgr, imuattitude;

type
  { mirror of the generated dev_custom_imu_config_t on the ESP-Mosaico
    anchor (gen_bmgr_codes/gen_board_device_custom.h): the yaml config
    is `address` only. Re-verify against the generated header after any
    board yaml change - the layout follows it, not this record. }
  TDevImuConfig = record
    name, dtype, chip: PChar;
    address: cint8;
    peripheral_count: cuint8;
    peripheral_name: PChar;
  end;
  PDevImuConfig = ^TDevImuConfig;

  TImuTilt = record
    imu: pointer;              { opaque bmi270 handle; nil = not opened }
    att: TImuAttitude;         { boot-pose baseline + the two formulas }
    function Start: boolean;
      { open the sensor declared by the board's `imu` device, config
        accel +-4G/100 Hz, enable, sample the boot-pose baseline.
        False = no declaration / no bus / sensor unusable (imu = nil). }
    function Read(out rollDeg, tiltDeg: double): boolean;
      { one I2C read + the two formulas. False = read failed (values
        undefined); retry on the next call. }
  end;

implementation

uses
  c_bmi270;

const
  G_PER_COUNT = 4.0 / 32768.0;      { +-4G range, int16 counts }

{ the accel read the core's Calibrate paces over }
function BmiReadG(handle: pointer; out ax, ay, az: double): boolean;
var
  d: Tb2SensData;
begin
  Result := (handle <> nil) and (bmi2_get_sensor_data(@d, handle) = BMI2_OK);
  if Result then
  begin
    ax := d.acc.x * G_PER_COUNT;
    ay := d.acc.y * G_PER_COUNT;
    az := d.acc.z * G_PER_COUNT
  end
end;

function TImuTilt.Start: boolean;
var
  cfgp: PDevImuConfig;
  bus: pointer;
  cfg: Tb2SensCfg;
  en: cuint8;
begin
  Result := false;
  imu := nil;
  if esp_board_manager_get_device_config('imu', pointer(@cfgp)) <> ESP_OK then
    exit;
  if (esp_board_manager_get_periph_handle(cfgp^.peripheral_name, @bus) <> ESP_OK)
     or (bus = nil) then
    exit;
  if bmi270_sensor_create_from_master_bus_with_address(
       bus, cuint8(cfgp^.address), @imu, @bmi270_config_file,
       BMI2_GYRO_CROSS_SENS_ENABLE or BMI2_CRT_RTOSK_ENABLE) <> ESP_OK then
    exit;

  fillchar(cfg, sizeof(cfg), 0);
  cfg.sens_type := BMI2_ACCEL;
  en := BMI2_ACCEL;
  if bmi2_get_sensor_config(@cfg, 1, imu) <> BMI2_OK then
    exit;
  cfg.u[0] := BMI2_ACC_ODR_100HZ;      { odr }
  cfg.u[1] := BMI2_ACC_NORMAL_AVG4;    { bwp }
  cfg.u[2] := BMI2_PERF_OPT_MODE;      { filter_perf }
  cfg.u[3] := BMI2_ACC_RANGE_4G;       { range }
  if (bmi2_set_sensor_config(@cfg, 1, imu) <> BMI2_OK) or
     (bmi2_sensor_enable(@en, 1, imu) <> BMI2_OK) then
    exit;

  att.Calibrate(imu, @BmiReadG);
  Result := true
end;

function TImuTilt.Read(out rollDeg, tiltDeg: double): boolean;
var
  d: Tb2SensData;
  ax, ay, az: double;
begin
  Result := false;
  rollDeg := 0;
  tiltDeg := 0;
  if (imu = nil) or (bmi2_get_sensor_data(@d, imu) <> BMI2_OK) then
    exit;
  ax := d.acc.x * G_PER_COUNT - att.ax0;
  ay := d.acc.y * G_PER_COUNT;
  az := d.acc.z * G_PER_COUNT;
  TiltAngles(ax, ay, az, rollDeg, tiltDeg);
  Result := true
end;

end.

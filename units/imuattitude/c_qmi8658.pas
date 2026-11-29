{ c_qmi8658 - Pascal binding (L1, C-ABI shadow) for the waveshare/qmi8658
  C component (v2.0.2 from the ESP Component Registry; the vendored
  header's own version string still says 1.0.0).

  Layer grammar (units/README.md): `c_<C component short name>` = L1
  binding - hand-converted C headers only, `cdecl; external` functions
  keep their C names; Pascal-native services live in unprefixed L2
  units (qmi8658imu.pas is this chip's tilt backend).

  Source: managed_components/waveshare__qmi8658 (waveshare-s3-bmgr SDK
  tree, pulled by the board yaml's `imu` device dependency)
    include/qmi8658.h   the whole public surface

  Layout facts (ILP32 both ABIs, verified against the component headers
  with a C static-assert probe):
    pointer 4 B, C int/enum 4 B, C float 4 B, bool 1 B.
    qmi8658_dev_t = 28 B: bus_handle@0, dev_handle@4, accel_lsb_div@8,
    gyro_lsb_div@10, accel_unit_mps2@12, gyro_unit_rads@13,
    display_precision@16 (2 B pad), timestamp@20, last_raw_timestamp@24.

  {$linklib waveshare__qmi8658,static} below resolves against the SDK
  build tree (build/esp-idf/waveshare__qmi8658/, in build.sh's derived
  -Fl dirs) - no --lib entry needed. NOTE: the ,static suffix is what
  makes FPC register the archive at all (bare {$linklib} silently
  links nothing here - observed 2026-11-28); units/README's link
  mechanics section is right and c_lvgl/mosaico_helpers' bare form
  deserves a re-check.

  Bound surface (the accelerometer path only - the L2 consumer reads
  roll/tilt off gravity; the gyro/temp/precision/wake surface is
  simply not carried):

    qmi8658_init            - add the I2C device on the caller's bus
                              (400 kHz), WHO_AM_I must answer 0x05,
                              CTRL1 = 0x60, then accel 8G/1000Hz +
                              gyro defaults (the L2 re-configures)
    qmi8658_set_accel_range / qmi8658_set_accel_odr
    qmi8658_enable_sensors  - CTRL7 enable bits
    qmi8658_read_accel      - one 6-byte burst read of AX_L..AZ_H,
                              MILLI-G out (raw * 1000 / lsb_div; the
                              unit flag stays at its init default mg)

  Caution: the header also declares qmi8658_read_accel_mg / _mps2 /
  read_gyro_dps / _rads, but the shipped archive does not DEFINE them
  (nm: no such T symbols) - binding those would fail to link. Use
  qmi8658_read_accel, whose output is milli-g at the init defaults. }

unit c_qmi8658;

{$mode objfpc}{$H+}
{$packrecords C}
{$minenumsize 4}

{$linklib waveshare__qmi8658,static}

interface

uses
  c_bmgr;   { esp_err_t and the stdint scalar surface }

{ ------------------------------------------------------ defines we use }

const
  { I2C address - which one answers is a board fact (AD0 strap) }
  QMI8658_ADDRESS_LOW  = $6A;
  QMI8658_ADDRESS_HIGH = $6B;

  { CTRL2 accel range field (bits 5:4 in this chip's encoding) }
  QMI8658_ACCEL_RANGE_4G  = $01;
  { CTRL2 accel ODR field (bits 3:0) - the closest step to the BMI270
    100 Hz contract; the ctrl task polls at 3 Hz }
  QMI8658_ACCEL_ODR_125HZ = $06;

  { CTRL7 sensor enable bits }
  QMI8658_ENABLE_ACCEL = $01;

{ ------------------------------------------------- C-ABI records }

type
  { struct qmi8658_dev_t - 28 B, see the header comment }
  PQmi8658Dev = ^Tqmi8658Dev;
  Tqmi8658Dev = record
    bus_handle: pointer;         { i2c_master_bus_handle_t }
    dev_handle: pointer;         { i2c_master_dev_handle_t }
    accel_lsb_div: cuint16;      { counts per g (8192 at +-4G) }
    gyro_lsb_div: cuint16;
    accel_unit_mps2: cbool;
    gyro_unit_rads: cbool;
    display_precision: cint;
    timestamp: cuint32;
    last_raw_timestamp: cuint32;
  end;

{ ------------------------------------------------ wrapper entry points }

{ esp_err_t qmi8658_init(qmi8658_dev_t *dev, i2c_master_bus_handle_t
    bus_handle, uint8_t i2c_addr) - validates WHO_AM_I = 0x05 }
function qmi8658_init(dev: PQmi8658Dev; bus_handle: pointer;
  i2c_addr: cuint8): esp_err_t; cdecl; external;

{ esp_err_t qmi8658_set_accel_range(dev, qmi8658_accel_range_t range) -
  the C enum travels as a 32-bit int }
function qmi8658_set_accel_range(dev: PQmi8658Dev;
  range: cint): esp_err_t; cdecl; external;

{ esp_err_t qmi8658_set_accel_odr(dev, qmi8658_accel_odr_t odr) }
function qmi8658_set_accel_odr(dev: PQmi8658Dev;
  odr: cint): esp_err_t; cdecl; external;

{ esp_err_t qmi8658_enable_sensors(dev, uint8_t enable_flags) }
function qmi8658_enable_sensors(dev: PQmi8658Dev;
  enable_flags: cuint8): esp_err_t; cdecl; external;

{ esp_err_t qmi8658_read_accel(dev, float *x, float *y, float *z) -
  MILLI-G at the init defaults (see the caution above) }
function qmi8658_read_accel(dev: PQmi8658Dev; var x, y, z: single
  ): esp_err_t; cdecl; external;

implementation

end.

-- Build configuration. Release/arcade packaging sets allow_dev = false, which makes
-- the --dev flag, telemetry, tuning and all debug keys unreachable.
return {
  allow_dev = true,
}

#!/bin/bash
#
# Before v1.5.0 the ISS and the other satellites were recorded by this script; now every satellite
# is recorded by receive_sat.sh. Kept so `at` jobs scheduled before the update still run.
exec "$(dirname "$0")/receive_sat.sh" "$@"

#!/bin/bash
#
# Applies the database schema updates that are missing. Each update adds a column (or, for
# 00, creates the tables); it is applied only when that column is not there yet. Only the
# updates actually applied are logged, plus one summary line.

. "$HOME/.raspberry-downlink.conf"
. "$DOWNLINK_HOME/scripts/common.sh"

SQL_CMD=/usr/bin/sqlite3
DB="$DOWNLINK_HOME/db/panel.db"

# script                              table           column that shows it is applied
MIGRATIONS=(
  "00_seed_schema.sql                 decoded_passes  id"
  "01_add_spectrogram_bool.sql        decoded_passes  has_spectrogram"
  "02_add_pristine_bool.sql           decoded_passes  has_pristine"
  "03_add_pass_azimuth_direction.sql  predict_passes  pass_start_azimuth"
  "04_add_capture_gain.sql            decoded_passes  gain"
  "05_add_pass_azimuth_at_max.sql     predict_passes  azimuth_at_max"
  "06_add_polar_az_el_bool.sql        decoded_passes  has_polar_az_el"
  "07_add_polar_direction_bool.sql    decoded_passes  has_polar_direction"
  "08_add_histogram_bool.sql          decoded_passes  has_histogram"
  "09_add_at_job_id.sql               predict_passes  at_job_id"
  "10_add_pass_quality.sql           decoded_passes  quality"
  "11_add_fail_reason.sql            predict_passes  fail_reason"
  "12_add_decoded.sql                decoded_passes  decoded"
  "13_add_channels.sql               decoded_passes  channels"
  "14_add_plan.sql                   predict_passes  plan"
  "15_add_freq_offset.sql            decoded_passes  freq_offset"
  "16_add_page_views.sql             page_views      visitor"
  "17_add_page_country.sql           page_views      country"
  "18_add_bans.sql                   bans            strikes"
  "19_add_geo.sql                    decoded_passes  sat_name"
  "20_add_stations.sql               decoded_passes  stations"
  "21_add_freq_checks.sql            freq_checks     ideal_ppm"
  "22_add_likes.sql                  image_likes     liker"
  "23_add_secrets.sql                secrets         value"
)

applied=0
for m in "${MIGRATIONS[@]}"; do
  read -r script table column <<< "$m"
  if ! $SQL_CMD "$DB" ".schema $table" | grep -qw "$column"; then
    log "Database: applying ${script}" "INFO"
    $SQL_CMD "$DB" < "$DOWNLINK_HOME/db_migrations/$script" || { log "Database: ${script} failed" "ERROR"; exit 1; }
    applied=$((applied + 1))
  fi
done

if [ $applied -eq 0 ]; then
  log "Database schema is up to date" "INFO"
else
  log "Database schema updated (${applied} change(s))" "INFO"
fi

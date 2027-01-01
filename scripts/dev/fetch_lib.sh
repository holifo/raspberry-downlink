#!/bin/bash
#
# The libraries the web panel uses, from npm at fixed versions into webpanel/public/assets/lib, so that
# the station serves them itself: the pages look right when other sites are down. They are in git: run this
# only to change a version, then raise CACHE in webpanel/public/sw.js. npm checks each package's checksum.
#
#   scripts/dev/fetch_lib.sh
set -euo pipefail
OUT=$(cd "$(dirname "$0")/../.." && pwd)/webpanel/public/assets/lib
# package@version, then the files wanted of it (folders keep their place: the styles look for fonts and pictures there)
LIST='
bootstrap@4.6.0                        dist/css/bootstrap.min.css dist/js/bootstrap.bundle.min.js LICENSE
jquery@3.5.1                           dist/jquery.slim.min.js LICENSE.txt
@fortawesome/fontawesome-free@5.7.0    css/all.css webfonts/fa-solid-900.woff2 webfonts/fa-regular-400.woff2 webfonts/fa-brands-400.woff2 LICENSE.txt
d3@7.9.0                               dist/d3.min.js LICENSE
topojson-client@3.1.0                  dist/topojson-client.min.js LICENSE
world-atlas@2.0.2                      countries-110m.json countries-50m.json LICENSE
satellite.js@5.0.0                     dist/satellite.min.js LICENSE.md
three@0.170.0                          build/three.module.min.js LICENSE
'
W=$(mktemp -d); trap 'rm -rf "$W"' EXIT
new="$W/vendor"; mkdir -p "$new"
while read -r pkg files; do
  [ -n "$pkg" ] || continue
  name=${pkg%@*}; name=${name##*/}
  mkdir "$W/$name"
  tgz=$(cd "$W/$name" && npm pack --silent "$pkg")
  tar -xzf "$W/$name/$tgz" -C "$W/$name"
  for f in $files; do
    mkdir -p "$new/$name/$(dirname "$f")"
    cp -r "$W/$name/package/$f" "$new/$name/$f"
  done
done <<< "$LIST"
find "$new" -type f -exec chmod 644 {} +
# the maps of the source that the last line names aren't here
find "$new" -type f \( -name '*.js' -o -name '*.css' \) -print0 | xargs -0 sed -i -E 's@^(//|/\*)# sourceMappingURL=[^ ]*( \*/)?$@@'
rm -rf "$OUT"; cp -r "$new" "$OUT"
du -sh "$OUT"

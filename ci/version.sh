#!/bin/sh
# The version this commit ships as (like 1.2.0): the top heading of ios/WhatsNew.md. Printed; 1.0.0 if there's none.
#     V=$(sh ci/version.sh)
v=$(sed -n 's/^## *\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\).*/\1/p' ios/WhatsNew.md 2>/dev/null | head -1)
echo "${v:-1.0.0}"

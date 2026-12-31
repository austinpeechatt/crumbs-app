# Sourced by the other tools: reads values from app/Config/Crumbs.xcconfig.
CRUMBS_XCCONFIG="$(cd "$(dirname "${BASH_SOURCE[0]}")/../app/Config" && pwd)/Crumbs.xcconfig"
crumbs_config() { # key -> value ("" when unset)
  sed -n "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*\([^[:space:]]*\).*/\1/p" "$CRUMBS_XCCONFIG" | tail -1
}

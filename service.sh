#!/system/bin/sh
MODDIR=${0%/*}

# Grant execution permission to the control script
chmod +x "$MODDIR/ddnsgo_ctrl.sh"

# Execute the control script
# This script handles startup and monitoring
exec "$MODDIR/ddnsgo_ctrl.sh"

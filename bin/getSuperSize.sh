#!/bin/bash
# blockdev --getsize64 /dev/block/by-name/super
device_code=$1
case "${device_code}" in
	# Realme GT 2 Pro (CN/Global/EU/IN)
	RE547F | RE547FL1 | RED8ACL1 | RMX3300 | RMX3301 | ferrarri) size=11274289152 ;;
	*) size=11274289152 ;;
esac
echo "$size"

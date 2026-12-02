#!/bin/bash
# Maakt een dagelijkse snapshot van de CRM-VM's op deze node en ruimt oude op.
# Staat op elke node, zodat het ook na een failover blijft werken.

BEWAAR=7                              # Aantal dagelijkse snapshots dat blijft staan
NAAM="daily-$(date +%F)"              # Bijvoorbeeld daily-2026-11-02

for vmid in 130 131 132; do
    # qm status lukt alleen op de node waar de VM draait, de rest slaat hij over
    qm status "$vmid" >/dev/null 2>&1 || continue

    # Maakt de snapshot, tenzij die van vandaag al bestaat
    if ! qm listsnapshot "$vmid" | grep -q "$NAAM"; then
        qm snapshot "$vmid" "$NAAM" --description "Automatische dagelijkse Twenty CRM snapshot"
    fi

    # Verwijdert alles behalve de nieuwste $BEWAAR snapshots
    qm listsnapshot "$vmid" | grep -o 'daily-[0-9-]*' | sort | head -n -"$BEWAAR" | while read -r oud; do
        qm delsnapshot "$vmid" "$oud"
    done
done

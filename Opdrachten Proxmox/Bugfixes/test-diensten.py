#!/usr/bin/env python3
"""Toont aan dat de diensten echt werken, niet alleen dat de machines aan staan.

Gebruik op de Ansible-VM: python3 test-diensten.py <pad naar inventory.ini>
Controleert WordPress, Twenty CRM en of elke guest in Prometheus UP staat.
Eindigt met exitcode 1 als een test faalt.
"""
import json
import subprocess
import sys
import urllib.error
import urllib.parse
import urllib.request

TIMEOUT = 8  # Seconden wachten per HTTP-verzoek


def laad_inventory(pad):
    # Laat Ansible de inventory lezen, zodat groepen en children kloppen
    uitvoer = subprocess.run(
        ["ansible-inventory", "-i", pad, "--list"],
        capture_output=True, text=True, check=True,
    )
    return json.loads(uitvoer.stdout)


def hosts_in_groep(inv, groep):
    # Geeft alle hosts van een groep terug, inclusief die van subgroepen
    data = inv.get(groep, {})
    hosts = list(data.get("hosts", []))
    for kind in data.get("children", []):
        hosts += hosts_in_groep(inv, kind)
    return sorted(set(hosts))


def ip_van(inv, host):
    # Zoekt het IP-adres van een host op
    return inv["_meta"]["hostvars"][host]["ansible_host"]


def http_status(url):
    # Geeft de HTTP-statuscode, of de foutmelding als er geen verbinding is
    try:
        with urllib.request.urlopen(url, timeout=TIMEOUT) as antwoord:
            return antwoord.status
    except urllib.error.HTTPError as fout:
        return fout.code
    except Exception as fout:
        return str(fout)


def prometheus_up(url):
    # Haalt per IP-adres op of Prometheus de guest kan bereiken (1 = UP)
    query = urllib.parse.quote('up{job="guests"}')
    with urllib.request.urlopen(f"{url}/api/v1/query?query={query}", timeout=TIMEOUT) as antwoord:
        resultaat = json.load(antwoord)["data"]["result"]
    return {r["metric"]["instance"].split(":")[0]: r["value"][1] for r in resultaat}


def toon(geslaagd, tekst):
    # Print één testresultaat en geeft door of het goed ging
    print(f"{'OK  ' if geslaagd else 'FOUT'} {tekst}")
    return geslaagd


def main():
    if len(sys.argv) != 2:
        sys.exit("Gebruik: test-diensten.py <pad naar inventory.ini>")

    inv = laad_inventory(sys.argv[1])
    resultaten = []

    print("--- WordPress: website antwoordt")
    for host in hosts_in_groep(inv, "wordpress_containers"):
        status = http_status(f"http://{ip_van(inv, host)}/")
        resultaten.append(toon(status == 200, f"{host}: HTTP {status}"))

    print("--- Twenty CRM: app en database antwoorden")
    for host in hosts_in_groep(inv, "twenty_crm"):
        # /client-config gebruikt de database, /healthz zou ook zonder tabellen 200 geven
        status = http_status(f"http://{ip_van(inv, host)}:3000/client-config")
        resultaten.append(toon(status == 200, f"{host}: HTTP {status}"))

    print("--- Monitoring: guest staat UP in Prometheus")
    monitor_ip = ip_van(inv, hosts_in_groep(inv, "monitoring")[0])
    try:
        targets = prometheus_up(f"http://{monitor_ip}:9090")
    except Exception as fout:
        toon(False, f"Prometheus niet bereikbaar: {fout}")
        sys.exit(1)
    for host in hosts_in_groep(inv, "guests"):
        waarde = targets.get(ip_van(inv, host))
        tekst = {"1": "UP", "0": "DOWN", None: "niet aangemeld"}.get(waarde, waarde)
        resultaten.append(toon(waarde == "1", f"{host}: {tekst}"))

    print(f"\n{sum(resultaten)} van {len(resultaten)} tests geslaagd")
    sys.exit(0 if all(resultaten) else 1)


if __name__ == "__main__":
    main()

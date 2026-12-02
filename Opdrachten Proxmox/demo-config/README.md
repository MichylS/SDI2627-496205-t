# demo-config

Alle configuratie van portfolio 1 (Proxmox) op één plek, zoals die op 3 november 2026 werkt.

- De playbooks en scripts zijn een kopie van [Bugfixes/](../Bugfixes/). Wat daar is aangepast en waarom, staat in [Bugfixes.md](../Bugfixes/Bugfixes.md).
- De bestanden in `proxmox/` en `monitoring/` komen rechtstreeks van het cluster.
- Oude versies van de scripts staan in `OUD/` in de hoofdmap van de repo.

## Indeling

```text
demo-config/
├── Demo-checklist.md   Stand per rubriekpunt, met uitleg van de fouten en oplossingen
├── Demo-commandos.md   Spiekbriefje met commando's voor tijdens de demo
├── ansible/            Playbooks, inventory en variabelen (gelijk aan Bugfixes/)
├── scripts/            Bash-scripts en testscript
├── proxmox/            Configuratie van het cluster
└── monitoring/         Prometheus-configuratie en installatiegids
```

## Bestanden

### ansible/

| Bestand | Waarvoor | Vault nodig |
|---------|----------|-------------|
| `inventory.ini` | Alle hosts en de groep `guests` | – |
| `vars.yml`, `twenty-vars.yml` | Instellingen van WordPress en Twenty | – |
| `wordpress.yml` | Uitrol WordPress; roept zelf de drie playbooks hieronder aan | Ja |
| `wordpress-afronden.yml` | Specs (1 core, 1 GB, 30 GB, 50 Mbps) en installatie van de site | Nee |
| `monitoring-agents.yml` | Node Exporter en aanmelden bij Prometheus | Nee |
| `firewall.yml` | Firewall voor WordPress en Twenty | Nee |
| `twenty-crm.yml` | Uitrol Twenty, inclusief afronden, monitoring, firewall en HA | Nee |
| `twenty-afronden.yml` | Maakt Twenty werkend: `.env`, swap, guest agent | Nee |
| `twenty-cloud-init.yaml.j2` | Cloud-init van de CRM-VM's | – |
| `twenty-snapshot.sh` | Dagelijkse snapshots, bewaart er 7 | – |
| `ha-crm.yml` | HA en spreiding van de CRM-VM's | Nee |
| `update-cluster.yml` | Updates van nodes en guests | Nee |

### scripts/

| Bestand | Waarvoor |
|---------|----------|
| `create-vm.sh`, `create-lxc.sh` | Test-VM 905 en test-LXC 906 (draaien op S1) |
| `ipset-koppelen.sh` | IP-sets aanmaken in de Proxmox-firewall |
| `test-diensten.py` | Test WordPress, Twenty en Prometheus (draaien als root) |

### proxmox/ en monitoring/

| Bestand | Bron |
|---------|------|
| `proxmox/storage.cfg` | `/etc/pve/storage.cfg`: Ceph-pool `Vmpool` |
| `proxmox/firewall/*.fw` | `/etc/pve/firewall/`: datacenter, WordPress 120-124, CRM 130-132 |
| `proxmox/cron/twenty-vm-snapshots` | `/etc/cron.d/` op elke node |
| `proxmox/ha-rules.json` | `ha-manager rules config`: voorkeursnode per CRM-VM |
| `monitoring/prometheus.yml` | `/etc/prometheus/prometheus.yml` op `10.24.20.10` |
| `monitoring/targets-guests.yml` | Lijst van guests die Ansible aanmaakt voor Prometheus |
| `monitoring/installatiegids.md` | Handmatige installatie van Prometheus en Grafana |

## Gebruiken

Op de Ansible-VM staan dezelfde playbooks in `/Ansible_scripts/Bugfixes` (en in `/Ansible_scripts/playbooksv2`).

```bash
su -                                                                 # Root nodig voor de SSH-keys
cd /Ansible_scripts/Bugfixes                                         # Map met de werkende playbooks
ansible-playbook -i inventory.ini wordpress.yml --ask-vault-pass     # Uitrol WordPress
ansible-playbook -i inventory.ini twenty-crm.yml                     # Uitrol Twenty CRM
python3 test-diensten.py inventory.ini                               # Alles testen
```

Gebruik geen `--limit`: daarmee sla je ook monitoring en firewall over.

## Bewust weggelaten

- `vault.yml` en SSH-keys: geheimen.

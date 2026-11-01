# Write-up: Docker reverse proxy en load balancing

## Inleiding

Voor deze opdracht is een webapplicatie opgezet in Docker op een Docker-VM
met IP-adres `10.24.20.72`. De VM draait op een Proxmox-node. Vanaf een
laptop wordt via de VPN verbinding gemaakt met het netwerk
`10.24.20.0/24`.

Het doel was eerst een reverse proxy te maken en daarna load balancing toe te
voegen. Nginx is hiervoor gebruikt.

## Docker tegenover LXC

Docker en LXC zijn beide vormen van containerisatie, maar ze worden meestal
voor een ander doel gebruikt.

Docker richt zich vooral op het uitvoeren van applicaties. Een applicatie
wordt verpakt in een image en draait als container. Met Docker Compose kunnen
meerdere containers samen één applicatie vormen. In deze opdracht zijn de
frontend, API, database en Nginx afzonderlijke services.

LXC is meer gericht op een volledig Linux-systeem. Een LXC-container heeft
een eigen userspace en lijkt daardoor meer op een lichte virtuele machine.
LXC-containers worden in Proxmox rechtstreeks als systeemcontainers beheerd.

| Docker | LXC |
|---|---|
| Gericht op applicaties en services | Gericht op volledige Linux-omgevingen |
| Werkt met images en Dockerfiles | Werkt met systeemtemplates |
| Docker Compose beheert meerdere services | Proxmox beheert de container |
| Geschikt voor frontend, API en database afzonderlijk | Geschikt voor een complete Debian-omgeving |

Docker kan in een Docker-VM op Proxmox worden gebruikt. Voor deze opdracht
past Docker beter, omdat de applicatie uit verschillende services bestaat die
met Docker Compose samen worden gestart. LXC zou ook mogelijk zijn, maar dan
zouden de services eerder in één systeemcontainer of met extra technieken
beheerd worden.

## Reverse proxy

Een reverse proxy staat tussen de client en de backendservers. De client
maakt alleen verbinding met Nginx. Nginx bepaalt daarna naar welke interne
service het verzoek wordt doorgestuurd.

```text
Laptop via VPN
      |
      v
10.24.20.72:80
      |
      v
Nginx reverse proxy
      |
      +--> web:3000
      |
      +--> api:3001
```

In de Docker Compose-configuratie is alleen Nginx op poort 80 gepubliceerd.
De frontend en API zijn alleen binnen het Docker-netwerk bereikbaar. Daarom
hoeft de gebruiker geen poort 3000 of 3001 te gebruiken.

De gebruiker opent:

```text
http://10.24.20.72/
```

Nginx stuurt dit intern door naar:

```text
http://web:3000
```

Een API-verzoek wordt als volgt gebruikt:

```text
http://10.24.20.72/api/users
```

Nginx stuurt dit door naar de backendroute:

```text
http://api:3001/users
```

Omdat HTTP standaard poort 80 gebruikt, hoeft het poortnummer niet in de URL
te staan.

## Load balancing

Na de eerste reverse-proxytest zijn drie API-services toegevoegd:

```text
api1
api2
api3
```

Alle drie gebruiken dezelfde backendcode en luisteren intern op poort 3001.
Elke container krijgt een eigen omgevingsvariabele:

```yaml
API_NAME: api1
API_NAME: api2
API_NAME: api3
```

De backend geeft deze naam terug in de JSON-response. Daardoor is zichtbaar
welke container een verzoek verwerkt heeft.

In de Nginx-configuratie is een upstreamgroep gemaakt:

```nginx
upstream backend_servers {
    server api1:3001;
    server api2:3001;
    server api3:3001;
}
```

De API-locatie gebruikt deze groep:

```nginx
location /api/ {
    proxy_pass http://backend_servers/;
}
```

Nginx gebruikt standaard round-robin load balancing. Verzoeken worden
verdeeld over de beschikbare API-containers.

## Uitvoeren en testen

De applicatie wordt op de Docker-VM vanuit de projectmap gestart:

```bash
docker compose config
docker compose down
docker compose up -d --build
docker compose ps
```

De services `web`, `api1`, `api2`, `api3`, `db` en `nginx` moeten actief zijn.
De Nginx-configuratie wordt gecontroleerd met:

```bash
docker compose exec nginx nginx -t
```

Daarna worden de drie API-containers rechtstreeks vanuit de Nginx-container
gecontroleerd:

```bash
docker compose exec nginx wget -qO- http://api1:3001/users
docker compose exec nginx wget -qO- http://api2:3001/users
docker compose exec nginx wget -qO- http://api3:3001/users
```

De responses moeten respectievelijk `api1`, `api2` en `api3` bevatten.

De load balancer wordt via Nginx getest:

```bash
for i in {1..12}; do
  curl -s http://127.0.0.1/api/users
  echo
done
```

De responses moeten wisselen tussen:

```text
api1
api2
api3
```

Vanaf de laptop wordt dezelfde test uitgevoerd via:

```text
http://10.24.20.72/api/users
```

In de browser kan met `F12` de tab **Network** worden geopend. Na het
verversen wordt het request `/api/users` geopend. In **Response** is te zien
welke API-container het verzoek heeft verwerkt.

In de **Console** kan ook worden getest:

```javascript
fetch("/api/users")
  .then(response => response.json())
  .then(data => console.log(data));
```

Als extra test wordt één backend tijdelijk gestopt:

```bash
docker compose stop api2
curl http://127.0.0.1/api/users
docker compose start api2
```

Tijdens het stoppen van `api2` moeten de verzoeken via `api1` en `api3` blijven
werken. Hiermee wordt gecontroleerd of de load balancer een niet-beschikbare
backend kan overslaan.

## Conclusie

De reverse proxy werkt wanneer de laptop via `10.24.20.72` de frontend en API
kan bereiken zonder de interne poorten te kennen. De load balancing werkt
wanneer de responses afwisselend van `api1`, `api2` en `api3` komen. Door
Docker Compose te gebruiken zijn de services reproduceerbaar en eenvoudig
gezamenlijk te starten en te testen.
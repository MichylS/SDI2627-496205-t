# Demo-commando's Kubernetes

Alle commando's draai je op **k8s-control** (`ssh ms@10.24.20.51`), tenzij er "laptop" staat.
Per onderdeel staat erbij wat je laat zien en een korte zin die je erbij kunt zeggen.

| Wat                | Adres                              |
|--------------------|------------------------------------|
| NGINX → Apache     | http://10.24.20.51:32759           |
| Adminer            | http://10.24.20.51:32761           |
| Helm dev / prod    | http://10.24.20.51:30080 / :30081  |
| Jinja dev / prod   | http://10.24.20.51:30090 / :30091  |
| ArgoCD-app         | http://10.24.20.51:30085           |
| ArgoCD UI          | https://10.24.20.51:31055          |

---

## 0. Voor de demo: alles checken

```bash
# Alle nodes moeten Ready zijn
kubectl get nodes
# Overzicht van alle pods in alle namespaces; alles hoort Running te zijn
kubectl get pods -A
# Pods die NIET Running zijn (moet leeg zijn, op Completed-pods na)
kubectl get pods -A | grep -v Running
```

---

## 1. Cluster (1 control plane + 2 workers)

```bash
# Toon de 3 nodes met hun IP, rol en versie
kubectl get nodes -o wide
# Onderdelen van de control plane (API-server, etcd, scheduler, controller-manager)
kubectl get pods -n kube-system -o wide
# Netwerkplugin Canal: draait op elke node één pod
kubectl get pods -n kube-system -l k8s-app=canal -o wide
```

> "Eén control plane die het cluster aanstuurt, en twee workers waar de apps op draaien. Ik heb het opgezet met kubeadm, en Canal regelt het netwerk tussen de nodes."

---

## 2. NGINX Deployment

```bash
# Deployment met 2 gewenste en 2 beschikbare replicas
kubectl get deployments -n web
# Details van de Deployment: replicas, image, strategie RollingUpdate
kubectl describe deployment nginx -n web
# Pods met de node waarop ze staan: één op worker1, één op worker2
kubectl get pods -n web -o wide
```

### Self-healing laten zien

```bash
# Kopieer de naam van een nginx-pod uit het vorige commando en verwijder hem
kubectl delete pod <nginx-pod-naam> -n web
# Kijk live mee: er komt meteen een nieuwe pod (stoppen met Ctrl+C)
kubectl get pods -n web -w
```

> "Ik verwijder een pod, en de Deployment ziet dat er nog maar 1 is in plaats van 2. Kubernetes start daarom meteen een nieuwe."

### Schalen (optioneel)

```bash
# Naar 3 replicas
kubectl scale deployment nginx -n web --replicas=3
# Controleren
kubectl get pods -n web -o wide
# Terug naar 2
kubectl scale deployment nginx -n web --replicas=2
```

---

## 3. NGINX Service (NodePort)

```bash
# nginx-nodeport (NodePort 80:32759) en apache-service (ClusterIP)
kubectl get svc -n web
# De pod-IP's waar de Service het verkeer naartoe stuurt
kubectl get endpoints -n web
```

```bash
# Laptop (cmd of PowerShell): NGINX bereiken via het IP van een node + NodePort
curl http://10.24.20.51:32759
# Werkt ook via een worker-IP, want NodePort staat open op elke node
curl http://10.24.20.52:32759
```

> "De Service zoekt de pods op hun label. Met NodePort is de app op elke node bereikbaar via dezelfde poort."

---

## 4. Apache achter NGINX (reverse proxy)

```bash
# Twee Deployments: apache (2) en nginx (2)
kubectl get deployments -n web
# Alle pods in web
kubectl get pods -n web -o wide
# De NGINX-config die als ConfigMap in de container staat
kubectl get configmap nginx-config -n web -o yaml
```

```bash
# Een paar keer achter elkaar opvragen: de hostname wisselt tussen de 2 Apache-pods
for i in 1 2 3 4 5 6; do curl -s http://10.24.20.51:32759; done
```

> "Je komt binnen bij NGINX. NGINX stuurt het verzoek door naar apache-service, en die verdeelt het over de twee Apache-pods. Aan de hostname zie je welke pod antwoordt."

---

## 5. Database + Adminer (aparte namespace + PVC)

```bash
# Alle namespaces; database en web zijn gescheiden
kubectl get ns
# Alles in de database-namespace: mariadb, adminer, services
kubectl get all -n database
# PVC is Bound aan een PV van 2Gi
kubectl get pvc -n database
# StorageClass local-path die de PV automatisch aanmaakt
kubectl get storageclass
```

```bash
# Root-wachtwoord van MariaDB uit de Secret halen (voor het inloggen bij Adminer)
kubectl get secret mariadb-secret -n database -o jsonpath='{.data.MARIADB_ROOT_PASSWORD}' | base64 -d; echo
```

Browser: http://10.24.20.51:32761
Systeem `MySQL`, server `mariadb-service`, gebruiker `root`, wachtwoord uit het commando hierboven.

### Laten zien dat de data blijft bestaan (PVC)

1. Maak in Adminer een database aan, bijvoorbeeld `demo`.
2. Verwijder de MariaDB-pod:

```bash
# MariaDB-pod verwijderen; de Deployment maakt een nieuwe aan
kubectl delete pod -n database -l app=mariadb
# Wachten tot de nieuwe pod Running en 1/1 is
kubectl get pods -n database -w
```

3. Ververs Adminer: database `demo` staat er nog.

> "De pod is nieuw, maar de data staat op de PVC. Daardoor ben ik niks kwijt."

---

## 6. Helm (keuze 1A)

```bash
cd ~/helm
# Structuur van de chart
find nginx-chart -type f
# Chart controleren op fouten
helm lint nginx-chart
# Beide releases: nginx-dev en nginx-prod
helm list -A
# Dev heeft 1 pod, prod heeft 2
kubectl get pods -n helm-dev
kubectl get pods -n helm-prod
```

```bash
# Dezelfde chart, andere pagina per omgeving
curl http://10.24.20.51:30080
curl http://10.24.20.51:30081
# Verschil tussen dev en prod zit alleen in dit bestand
cat values-prod.yaml
```

### Upgrade en rollback

```bash
# Dev naar 2 replicas, zonder een bestand aan te passen
helm upgrade nginx-dev nginx-chart -n helm-dev --set replicaCount=2
# Pagina toont nu Replicas: 2
curl http://10.24.20.51:30080
# Geschiedenis van de release
helm history nginx-dev -n helm-dev
# Terug naar revision 1
helm rollback nginx-dev 1 -n helm-dev
# Weer 1 pod en Replicas: 1
kubectl get pods -n helm-dev
curl http://10.24.20.51:30080
```

> "Eén chart, twee values-bestanden geven dev en prod. Helm houdt elke versie bij, dus terugdraaien kan met één commando."

---

## 7. Jinja (keuze 1B)

```bash
cd ~/jinja
# De template met variabelen, if en for-loop
cat templates/k8s-app.yaml.j2
# De instellingen van dev en prod
cat values/dev.yaml values/prod.yaml
# YAML opnieuw genereren uit template + values
python3 render.py values/dev.yaml output/dev.yaml
python3 render.py values/prod.yaml output/prod.yaml
# Alleen de waarden verschillen, de structuur is gelijk
diff output/dev.yaml output/prod.yaml
# Toepassen (verandert niks als het al zo draait)
kubectl apply -f output/dev.yaml -f output/prod.yaml
```

```bash
# Dev = NGINX, prod = Apache, uit dezelfde template
curl -s http://10.24.20.51:30090 | grep title
curl -s http://10.24.20.51:30091 | grep -i works
```

> "Helm gebruikt Go-templates, geen Jinja. Daarom heb ik Jinja apart gedaan met een Python-script dat de YAML maakt. Die pas ik daarna zelf toe met kubectl."

---

## 8. ArgoCD / GitOps (keuze 2)

```bash
# ArgoCD-onderdelen draaien
kubectl get pods -n argocd
# App-status: Synced + Healthy
kubectl get applications -n argocd
# Wat ArgoCD heeft uitgerold
kubectl get all -n gitops
# Admin-wachtwoord voor de UI
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath="{.data.password}" | base64 -d; echo
```

Browser: https://10.24.20.51:31055 (gebruiker `admin`, certificaatwaarschuwing accepteren)

### Demo 1: wijziging in Git → cluster volgt

Laptop, in je clone van `k8s-gitops`:

```bash
# Eerst de laatste versie ophalen, anders wordt de push geweigerd
git pull
# In apps/nginx-gitops/values.yaml: replicaCount en/of message aanpassen
git add apps/nginx-gitops/values.yaml
git commit -m "demo: replicas en tekst aangepast"
git push
```

In de UI op **Refresh** klikken (anders duurt het max ~3 minuten), daarna:

```bash
# Aantal pods volgt Git
kubectl get pods -n gitops
# Nieuwe tekst op de pagina
curl http://10.24.20.51:30085
```

### Demo 2: handmatige wijziging → self-heal

```bash
# Buiten Git om opschalen naar 5
kubectl scale deployment nginx-gitops -n gitops --replicas=5
# Live meekijken: ArgoCD haalt de extra pods weer weg (Ctrl+C om te stoppen)
kubectl get pods -n gitops -w
# Weer Synced
kubectl get applications -n argocd
```

> "Git is de enige waarheid. Wijzigingen doe ik in Git, en ArgoCD zet ze door. Wat niet in Git staat, draait ArgoCD terug."

---

## 9. NetworkPolicies (keuze 3)

```bash
cd ~/netpol
# De drie policies
kubectl get networkpolicy -A
# YAML van een policy laten zien
cat web-deny-egress-to-database.yaml
cat mariadb-allow-adminer-only.yaml
```

### Vóór: policies tijdelijk weghalen

```bash
# Policies verwijderen om de situatie zonder blokkade te laten zien
kubectl delete -f web-deny-egress-to-database.yaml -f database-deny-egress-to-web.yaml -f mariadb-allow-adminer-only.yaml

# database -> web: krijgt antwoord van Apache
kubectl run nettest -n database --rm -i --restart=Never --image=busybox:1.36 -- sh -c 'sleep 2; wget -T 3 -qO- http://apache-service.web.svc.cluster.local; echo exit=$?'
# web -> database: "Connection reset by peer" = er WAS verbinding met MariaDB
kubectl run nettest -n web --rm -i --restart=Never --image=busybox:1.36 -- sh -c 'sleep 2; wget -T 3 -qO- http://mariadb-service.database.svc.cluster.local:3306; echo exit=$?'
```

### Na: policies weer toepassen

```bash
# Policies terugzetten
kubectl apply -f web-deny-egress-to-database.yaml -f database-deny-egress-to-web.yaml -f mariadb-allow-adminer-only.yaml

# database -> web: download timed out
kubectl run nettest -n database --rm -i --restart=Never --image=busybox:1.36 -- sh -c 'sleep 2; wget -T 3 -qO- http://apache-service.web.svc.cluster.local; echo exit=$?'
# web -> database: download timed out
kubectl run nettest -n web --rm -i --restart=Never --image=busybox:1.36 -- sh -c 'sleep 2; wget -T 3 -qO- http://mariadb-service.database.svc.cluster.local:3306; echo exit=$?'
# andere namespace -> web: werkt nog (alleen web<->database is geblokkeerd)
kubectl run nettest -n default --rm -i --restart=Never --image=busybox:1.36 -- sh -c 'sleep 2; wget -T 3 -qO- http://apache-service.web.svc.cluster.local; echo exit=$?'
```

```bash
# De apps zelf werken nog: NGINX -> Apache, en Adminer in de browser
curl http://10.24.20.51:32759
```

> "Zonder policy kan alles met alles praten. Met de policy kunnen web en database elkaar niet meer bereiken, en MariaDB laat alleen Adminer binnen. Flannel kan dit niet, daarom gebruik ik Canal."

---

## 10. RBAC (keuze 5)

```bash
cd ~/rbac
# Rollen en bindings
kubectl get clusterroles | grep -E "NAME|cluster-admin|developer|^view"
kubectl get clusterrolebindings | grep -E "NAME|admin-binding|developer-binding|viewer-binding"
# Wat de developer-rol mag
kubectl describe clusterrole developer
```

### Overzicht per user

```bash
# Per user: mag hij pods maken, verwijderen en rolebindings maken?
for u in admin developer viewer; do
  echo "== $u =="
  echo -n "pods aanmaken:     "; kubectl --kubeconfig=$u.kubeconfig auth can-i create pods -n web
  echo -n "pods verwijderen:  "; kubectl --kubeconfig=$u.kubeconfig auth can-i delete pods -n web
  echo -n "rolebinding maken: "; kubectl --kubeconfig=$u.kubeconfig auth can-i create rolebindings -n web
done
```

### Admin

```bash
# Mag alles, ook RBAC
kubectl --kubeconfig=admin.kubeconfig get nodes
kubectl --kubeconfig=admin.kubeconfig auth can-i create clusterrolebindings
```

### Developer

```bash
# Mag aanmaken, lezen en verwijderen
kubectl --kubeconfig=developer.kubeconfig create namespace rbac-test
kubectl --kubeconfig=developer.kubeconfig create deployment test-app --image=nginx:stable -n rbac-test
kubectl --kubeconfig=developer.kubeconfig get pods -n rbac-test
kubectl --kubeconfig=developer.kubeconfig delete deployment test-app -n rbac-test
# Mag zichzelf GEEN admin maken: Forbidden
kubectl --kubeconfig=developer.kubeconfig create clusterrolebinding hack --clusterrole=cluster-admin --user=developer
```

### Viewer

```bash
# Mag lezen
kubectl --kubeconfig=viewer.kubeconfig get pods -n web
# Mag niks verwijderen: Forbidden
kubectl --kubeconfig=viewer.kubeconfig delete deployment nginx -n web
# Mag geen wachtwoorden (Secrets) zien: Forbidden
kubectl --kubeconfig=viewer.kubeconfig get secrets -n database
```

```bash
# Opruimen als admin
kubectl delete namespace rbac-test
```

> "Een user is een certificaat met de naam in het CN-veld. Met een binding koppel ik die naam aan een rol. De developer kan geen rechten beheren, anders kan hij zichzelf admin maken."

---

## Noodknoppen als iets misgaat

```bash
# Waarom draait een pod niet? Kijk onderaan bij Events
kubectl describe pod <pod-naam> -n <namespace>
# Logs van de container
kubectl logs <pod-naam> -n <namespace>
# Deployment opnieuw starten
kubectl rollout restart deployment <naam> -n <namespace>
# Blijft er een nettest-pod hangen? Weghalen
kubectl delete pod nettest -n <namespace>
# Hoeveel CPU/RAM is er nog vrij per node
kubectl describe nodes | grep -A 5 "Allocated resources"
```

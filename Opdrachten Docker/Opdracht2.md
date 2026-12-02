opdrachtluidt: 
Bekijk de volgende YouTube video : Docker networking is crazy (https://www.youtube.com/watch?v=bKFMS5C4CG0). Zet twee MySQL (
lesson8 van opdracht 1) Zet elke server in een apart subnet. Controleer of je vanuit jouw eigen subnet (waar ook de Proxmox nodes opstaan),
je de MySQL containers kunt benaderen en of de servers elkaar kunnen benaderen. Mocht dat niet lukken pas dan de setting aan zodat wel
kan, script deze. Maak een korte beschrijving hoe je meerdere subnetten kunt creëren met Docker en waarom dit nuttig kan zijn. Plaats
deze ook op je repository.

ot@docker-s2:~# sudo docker network create -d ipvlan \
root@docker-s2:~# docker network create -d ipvlan \
--subnet 10.24.20.0/24 \
-o parent=eth0 -o ipvlan_mode=l3 \
--subnet 10.24.21.0/24 \
SQLNETWERK

nnetwerk aanmaken

cointainers toevoegen

sudo docker run -itd --rm --network SQLNETWERK --ip 10.24.20.33 --name mysql-1 -e MYSQL_ROOT_PASSWORD=geheim mysql:8.0

sudo docker run -itd --rm --network SQLNETWERK --ip 10.24.21.34 --name mysql-2 -e MYSQL_ROOT_PASSWORD=geheim mysql:8.0

sudo docker inspect SQLNETWERK




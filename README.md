# TP Docker : WordPress + MySQL

Mise en place d'un site WordPress relié à une base MySQL avec Docker, en trois étapes :

1. **Niveau 1** : tout en ligne de commande, avec un réseau et des volumes
2. **Niveau 2** : image personnalisée, health check, redémarrage automatique, limite de mémoire et fichier `.env`
3. **Niveau 3** : toute la stack dans un `docker-compose.yml`, avec phpMyAdmin

**Environnement :** Windows, WSL 2 (Ubuntu), Docker Desktop

> Les mots de passe sont masqués sur les captures et remplacés par `<...>` dans les commandes.

## Sommaire

- [Lancer le projet](#lancer-le-projet)
- [Architecture](#architecture)
- [Niveau 1 : WordPress et MySQL en CLI](#niveau-1--wordpress-et-mysql-en-cli)
- [Niveau 2 : image, health check et limites](#niveau-2--image-health-check-et-limites)
- [Niveau 3 : Docker Compose](#niveau-3--docker-compose)
- [Erreurs rencontrées](#erreurs-rencontrées)

## Lancer le projet

```bash
# Depuis le dossier du projet
cp .env.example .env          # puis modifier les mots de passe dans .env
docker volume create db_data
docker volume create wp_data
docker compose up -d --build
```

| Service | Adresse |
|---|---|
| WordPress | http://localhost:3000 |
| phpMyAdmin | http://localhost:8081 |
| MySQL | non accessible depuis l'hôte |

Pour arrêter : `docker compose down`. Les données restent dans les volumes.

## Architecture

| Conteneur | Image | Port sur l'hôte | Volume |
|---|---|---|---|
| `web` | `wordpress-tp:1.0` (basée sur `wordpress:6.8-php8.3-apache`) | 3000 | `wp_data` |
| `db` | `mysql:8.4` | aucun | `db_data` |
| `phpmyadmin` | `phpmyadmin:5.2` | 8081 | aucun |

Les conteneurs sont sur le même réseau Docker. WordPress et phpMyAdmin joignent MySQL par son nom, `db`, sans avoir besoin de connaître son adresse IP.

---

## Niveau 1 : WordPress et MySQL en CLI

### Vérifier que Docker fonctionne

```bash
docker run hello-world
```

![hello-world](captures/00-hello-world.png)

### 1. Créer le réseau et les volumes

```bash
docker network create wp-net
docker volume create db_data
docker volume create wp_data
```

Le réseau permet aux deux conteneurs de communiquer par leur nom. Les volumes conservent les données même si les conteneurs sont supprimés.

![Réseau et volumes](captures/n1-01-reseau-volumes.png)

### 2. Lancer MySQL

```bash
docker run -d --name db --network wp-net \
  -e MYSQL_ROOT_PASSWORD=<mot_de_passe_root> \
  -e MYSQL_DATABASE=wordpress \
  -e MYSQL_USER=tpuser \
  -e MYSQL_PASSWORD=<mot_de_passe> \
  -v db_data:/var/lib/mysql \
  mysql:8.4
```

WordPress utilise le compte `tpuser`, qui n'a de droits que sur la base `wordpress`, et non le compte `root`. C'est le principe du moindre privilège.

![Lancement de MySQL](captures/n1-02-mysql-run.png)

Je vérifie ensuite que MySQL est prêt. C'est la ligne avec `port: 3306` qui compte : celle avec `port: 0` correspond au serveur temporaire de l'initialisation.

```bash
docker ps
docker logs db 2>&1 | grep "ready for connections"
```

![MySQL prêt](captures/n1-03-mysql-pret.png)

### 3. Lancer WordPress sur le port 3000

```bash
docker run -d --name web --network wp-net \
  -e WORDPRESS_DB_HOST=db:3306 \
  -e WORDPRESS_DB_USER=tpuser \
  -e WORDPRESS_DB_PASSWORD=<mot_de_passe> \
  -e WORDPRESS_DB_NAME=wordpress \
  -v wp_data:/var/www/html \
  -p 3000:80 \
  wordpress:6.8-php8.3-apache
```

`-p 3000:80` redirige le port 3000 de ma machine vers le port 80 du conteneur. `db:3306` désigne le conteneur MySQL par son nom.

![Lancement de WordPress](captures/n1-04-wordpress-run.png)

```bash
docker ps
```

`web` est publié sur le port 3000. `db` affiche `3306/tcp` sans flèche : il n'est joignable que depuis le réseau Docker.

![Les deux conteneurs](captures/n1-05-docker-ps.png)

### 4. Installer WordPress

Sur http://localhost:3000, je choisis la langue, puis je crée le compte administrateur du site. Ce compte est différent de celui de la base de données.

![Choix de la langue](captures/n1-06-wordpress-langue.png)
![Formulaire d'installation](captures/n1-07-wordpress-installation.png)
![Tableau de bord](captures/n1-08-wordpress-tableau-de-bord.png)

### 5. Créer un article

![Article publié](captures/n1-09-article-publie.png)
![Article avant suppression](captures/n1-10-article-avant.png)

### 6. Arrêter et supprimer les conteneurs

```bash
docker stop web db
docker rm web db
```

![Arrêt et suppression](captures/n1-11-stop-rm.png)

Les conteneurs `web` et `db` ont disparu, mais les volumes `db_data` et `wp_data` sont toujours là. Les éléments `tp3` viennent d'un autre TP.

```bash
docker ps -a
docker volume ls
```

![Volumes conservés](captures/n1-12-volumes-conserves.png)

Le site ne répond plus :

![Site inaccessible](captures/n1-13-site-inaccessible.png)

### 7. Relancer et vérifier la persistance

Je relance les deux mêmes commandes `docker run`. Les identifiants des conteneurs ont changé : ce sont bien de nouveaux conteneurs, branchés sur les anciens volumes.

![MySQL relancé](captures/n1-14-mysql-relance.png)
![WordPress relancé](captures/n1-15-wordpress-relance.png)

**L'article est toujours présent.**

![Article après recréation](captures/n1-16-article-apres.png)

---

## Niveau 2 : image, health check et limites

### 1. Mettre les mots de passe dans un fichier `.env`

Le fichier `.env` contient les mots de passe. Il est listé dans `.gitignore` pour ne pas être envoyé sur GitHub, et dans `.dockerignore` pour ne pas se retrouver dans l'image. Le fichier `.env.example` sert de modèle.

![Fichier .env](captures/n2-01-env.png)

### 2. Créer le Dockerfile avec un health check

```dockerfile
FROM wordpress:6.8-php8.3-apache

HEALTHCHECK --interval=30s --timeout=5s --start-period=30s --retries=3 \
  CMD curl -f http://localhost/wp-login.php || exit 1

EXPOSE 80
```

Toutes les 30 secondes, Docker vérifie que la page de connexion répond. Après 3 échecs d'affilée, le conteneur passe en `unhealthy`.

![Dockerfile](captures/n2-02-dockerfile.png)

### 3. Construire l'image

```bash
docker build -t wordpress-tp:1.0 .
```

![Build](captures/n2-03-build.png)

### 4. Recréer les conteneurs

```bash
docker images wordpress-tp
docker rm -f web db
source .env
```

`source .env` charge les variables dans le terminal. Les mots de passe n'apparaissent donc plus dans les commandes.

![Image et suppression](captures/n2-04-image-et-suppression.png)

```bash
docker run -d --name db --network wp-net \
  --restart unless-stopped \
  -e MYSQL_ROOT_PASSWORD="$MYSQL_ROOT_PASSWORD" \
  -e MYSQL_DATABASE="$MYSQL_DATABASE" \
  -e MYSQL_USER="$MYSQL_USER" \
  -e MYSQL_PASSWORD="$MYSQL_PASSWORD" \
  -v db_data:/var/lib/mysql \
  mysql:8.4
```

![MySQL niveau 2](captures/n2-05-mysql-run.png)

```bash
docker run -d --name web --network wp-net \
  --restart unless-stopped \
  --memory 512m \
  -e WORDPRESS_DB_HOST=db:3306 \
  -e WORDPRESS_DB_USER="$MYSQL_USER" \
  -e WORDPRESS_DB_PASSWORD="$MYSQL_PASSWORD" \
  -e WORDPRESS_DB_NAME="$MYSQL_DATABASE" \
  -v wp_data:/var/www/html \
  -p 3000:80 \
  wordpress-tp:1.0
```

- `--restart unless-stopped` : Docker relance le conteneur s'il plante, sauf si je l'ai arrêté moi-même.
- `--memory 512m` : WordPress ne peut pas utiliser plus de 512 Mo de mémoire.

![WordPress niveau 2](captures/n2-06-wordpress-run.png)

### 5. Vérifier

**Health check** : `web` est en `(healthy)`.

```bash
docker ps
```

![Healthy](captures/n2-07-healthy.png)

**Mémoire** : la limite est bien de 512 Mio.

```bash
docker stats --no-stream web
```

![Mémoire](captures/n2-08-memoire.png)

**Restart policy**

```bash
docker inspect -f '{{.Name}} : {{.HostConfig.RestartPolicy.Name}}' web db
```

![Restart policy](captures/n2-09-restart-policy.png)

**Réseau** : `web` (172.19.0.3) et `db` (172.19.0.2) sont sur le même réseau, de type bridge.

```bash
docker network inspect wp-net
```

![Inspection du réseau](captures/n2-10-network-inspect.png)

---

## Niveau 3 : Docker Compose

Toute la stack est décrite dans [`docker-compose.yml`](docker-compose.yml) :

- `db` n'a pas de section `ports`, donc MySQL n'est pas publié sur l'hôte.
- `depends_on` avec `service_healthy` attend que MySQL soit prêt avant de lancer WordPress et phpMyAdmin.
- Les variables viennent automatiquement du fichier `.env`.
- Les volumes sont déclarés `external` pour réutiliser ceux des niveaux 1 et 2, avec l'article.

### 1. Vérifier le fichier et supprimer les anciens conteneurs

```bash
docker compose config --quiet && echo "Fichier OK"
docker rm -f web db
```

![Fichier OK](captures/n3-01-compose-config.png)

![Suppression des anciens conteneurs](captures/n3-02-suppression-anciens.png)

### 2. Lancer la stack

```bash
docker compose up -d
```

![Compose up](captures/n3-03-compose-up.png)

```bash
docker compose ps
```

![Compose ps](captures/n3-04-compose-ps.png)

### 3. Utiliser phpMyAdmin sur le port 8081

![Connexion](captures/n3-05-phpmyadmin-connexion.png)

phpMyAdmin se connecte au serveur `db`. On retrouve les tables créées par WordPress :

![Tables](captures/n3-06-phpmyadmin-tables.png)

L'article est dans la table `wp_posts`, avec l'ID 5 :

![Article dans la base](captures/n3-07-phpmyadmin-article.png)

### 4. Arrêter et relancer

```bash
docker compose down
docker compose ps
docker volume ls
```

Les conteneurs et le réseau sont supprimés, mais pas les volumes.

![Compose down](captures/n3-08-compose-down.png)

```bash
docker compose up -d
```

**WordPress fonctionne et l'article est toujours là.**

![WordPress fonctionnel](captures/n3-09-article-final.png)

---

## Erreurs rencontrées

### 1. `The command 'docker' could not be found in this WSL 2 distro`

![Intégration WSL](captures/err-01-integration-wsl.png)

- **Cause :** l'intégration WSL de Docker Desktop n'était pas activée pour Ubuntu.
- **Correction :** l'activer dans les paramètres de Docker Desktop (*WSL integration*), puis rouvrir le terminal.

### 2. Changer l'utilisateur MySQL après le premier démarrage

J'avais d'abord créé la base avec l'utilisateur `wp`, puis j'ai voulu en changer.

![Premier utilisateur](captures/err-02-mysql-premier-utilisateur.png)

- **Cause :** `MYSQL_USER` et `MYSQL_PASSWORD` ne sont lus que si le volume est vide. Relancer le conteneur avec d'autres valeurs n'aurait rien changé.
- **Correction :** supprimer le conteneur et le volume, puis les recréer. La base était encore vide, donc rien n'a été perdu.

![Volume recréé](captures/err-02-mysql-volume-recree.png)

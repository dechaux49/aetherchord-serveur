#!/bin/bash
# Installation du serveur de jeu Aetherchord sur Ubuntu.
# Usage (sur le VPS) : curl -fsSL https://raw.githubusercontent.com/dechaux49/aetherchord-serveur/main/installer.sh | sudo bash
# Le script peut être relancé sans danger : il remet tout en ordre.
set -euo pipefail

DEPOT_URL="https://github.com/dechaux49/aetherchord-serveur.git"
GODOT_URL="https://github.com/godotengine/godot-builds/releases/download/4.8-stable/Godot_v4.8-stable_linux.x86_64.zip"
GODOT_SHA512="3b56f9fe8f0ea24c9af9ed820d6f7897664aef4aa0fba5fa8cfc2ed6022782bba1a7a1ca69b940e680b0e942b3e154c651db1609c9eb9c96f31f2fad8352193b"
PORT_JEU=24567
BASE=/opt/aetherchord

dire() { echo; echo "=== $* ==="; }

if [ "$(id -u)" -ne 0 ]; then echo "Lance ce script avec sudo."; exit 1; fi


dire "1/6 Paquets nécessaires"
export DEBIAN_FRONTEND=noninteractive
apt-get -o DPkg::Lock::Timeout=900 update -qq
apt-get -o DPkg::Lock::Timeout=900 install -y -qq curl unzip git ufw ca-certificates gnupg debian-keyring debian-archive-keyring apt-transport-https >/dev/null

dire "2/6 Compte dédié au jeu"
id aetherchord >/dev/null 2>&1 || useradd --system --home-dir /var/lib/aetherchord --create-home --shell /usr/sbin/nologin aetherchord
mkdir -p "$BASE/bin"

dire "3/6 Moteur Godot 4.8 officiel (vérifié par empreinte)"
if [ ! -x "$BASE/bin/godot" ]; then
  tmp=$(mktemp -d)
  curl -fsSL -o "$tmp/godot.zip" "$GODOT_URL"
  echo "$GODOT_SHA512  $tmp/godot.zip" | sha512sum -c --quiet -
  unzip -q "$tmp/godot.zip" -d "$tmp"
  install -m 755 "$tmp/Godot_v4.8-stable_linux.x86_64" "$BASE/bin/godot"
  rm -rf "$tmp"
fi
echo "Godot prêt."

dire "4/6 Données du jeu"
if [ -d "$BASE/depot/.git" ]; then
  git -C "$BASE/depot" fetch -q --depth 1 origin main && git -C "$BASE/depot" reset -q --hard origin/main
else
  rm -rf "$BASE/depot"
  git clone -q --depth 1 "$DEPOT_URL" "$BASE/depot"
fi
chown -R root:root "$BASE"
chmod -R a+rX "$BASE"
echo "Version : $(cat "$BASE/depot/VERSION" 2>/dev/null || echo inconnue)"

dire "5/6 Service qui démarre tout seul"
cat > /etc/systemd/system/aetherchord.service <<UNIT
[Unit]
Description=Serveur de jeu Aetherchord
After=network-online.target
Wants=network-online.target

[Service]
User=aetherchord
Group=aetherchord
Environment=HOME=/var/lib/aetherchord
WorkingDirectory=/var/lib/aetherchord
ExecStart=$BASE/bin/godot --headless --main-pack $BASE/depot/aetherchord.pck -- --server --port=$PORT_JEU --max-players=100 --rapport=1
Restart=always
RestartSec=3
NoNewPrivileges=yes
ProtectSystem=strict
ProtectHome=yes
PrivateTmp=yes
PrivateDevices=yes
ReadWritePaths=/var/lib/aetherchord
MemoryMax=2G

[Install]
WantedBy=multi-user.target
UNIT

# Rév. 136 — journaux du système plafonnés à 300 Mo (les plus anciens sont effacés tout seuls).
mkdir -p /etc/systemd/journald.conf.d
printf '[Journal]\nSystemMaxUse=300M\n' > /etc/systemd/journald.conf.d/aetherchord.conf
systemctl restart systemd-journald || true

# Rév. 140 — sauvegardes (décision de Quentin, 22/12/2026) : on garde sur le serveur les 3 copies les plus
# récentes des données des joueurs et les 3 versions précédentes du jeu ; les plus anciennes sont effacées
# toutes seules. Une copie n'efface jamais les anciennes tant qu'elle n'a pas été vérifiée.
mkdir -p /var/backups/aetherchord/donnees /var/backups/aetherchord/versions
chown -R root:root /var/backups/aetherchord
chmod -R go-rwx /var/backups/aetherchord

cat > /usr/local/bin/aetherchord-sauvegarde <<'SAUVE'
#!/bin/bash
# Copie vérifiée des données des joueurs. Usage : aetherchord-sauvegarde [motif]
# Garde les 3 copies valides les plus récentes dans /var/backups/aetherchord/donnees.
set -euo pipefail
SRC=/var/lib/aetherchord
DEST=/var/backups/aetherchord/donnees
GARDER=3
motif=$(printf '%s' "${1:-quotidienne}" | tr -cd 'a-z0-9-' | cut -c1-24)
[ -n "$motif" ] || motif=quotidienne
mkdir -p "$DEST"
chmod 700 "$DEST"
if [ ! -d "$SRC" ] || [ -z "$(find "$SRC" -type f -not -path '*/logs/*' -not -path '*/shader_cache/*' -print -quit 2>/dev/null)" ]; then
  echo "Sauvegarde : aucune donnée de joueur pour l'instant, rien à copier."
  exit 0
fi
# Place libre : au moins deux fois la taille des données, sinon on ne tente rien (les copies en place restent).
taille=$(du -sk --exclude=logs --exclude=shader_cache "$SRC" | cut -f1)
libre=$(df -Pk "$DEST" | awk 'NR==2 {print $4}')
if [ "$libre" -lt $((taille * 2 + 51200)) ]; then
  echo "SAUVEGARDE IMPOSSIBLE : place disque insuffisante (${libre} Ko libres, ${taille} Ko de données)." >&2
  exit 1
fi
nom="$(date -u +%Y%m%d-%H%M%S)-$motif.tar.gz"
tmp="$DEST/.en-cours-$nom"
trap 'rm -f -- "${tmp:?}"' EXIT
# Les fichiers du jeu sont écrits d'un bloc (fichier provisoire puis renommage) : chacun est entier dans la copie.
# Si un fichier change pendant la lecture, tar le signale (code 1) : on recommence, trois essais au plus.
code=2
for essai in 1 2 3; do
  code=0
  tar -C "$SRC" --exclude='./.cache' --exclude='*/logs' --exclude='*/shader_cache' -czf "$tmp" . || code=$?
  [ "$code" -eq 1 ] || break
  sleep 2
done
if [ "$code" -gt 1 ]; then
  echo "SAUVEGARDE ÉCHOUÉE : tar a rendu le code $code." >&2
  exit 1
fi
# Vérification : archive lisible de bout en bout, non vide, et chaque fichier JSON qu'elle contient est lisible.
gzip -t "$tmp"
fichiers=$(tar -tzf "$tmp" | grep -vc '/$' || true)
if [ "$fichiers" -lt 1 ]; then
  echo "SAUVEGARDE ÉCHOUÉE : archive vide." >&2
  exit 1
fi
verif=ok
if command -v python3 >/dev/null 2>&1; then
  python3 -I - "$tmp" <<'PY' || verif=douteuse
import json, sys, tarfile
mauvais = []
with tarfile.open(sys.argv[1], "r:gz") as archive:
    for membre in archive:
        if membre.isfile() and membre.name.endswith(".json"):
            try:
                json.load(archive.extractfile(membre))
            except Exception as erreur:
                mauvais.append(f"{membre.name} ({erreur})")
if mauvais:
    sys.exit("Fichier de données illisible dans la copie : " + ", ".join(mauvais[:5]))
PY
fi
if [ "$verif" = douteuse ]; then
  # Un fichier de données est déjà abîmé sur le serveur : cette copie ne compte pas parmi les 3 bonnes et ne
  # chasse aucune d'elles. Elle est gardée à part (une seule, remplacée à chaque fois) pour pouvoir l'examiner.
  # On ne bloque pas la suite : une mise à jour peut justement apporter la réparation.
  chmod 600 "$tmp"
  mv "$tmp" "$DEST/copie-a-verifier.tar.gz.garde"
  trap - EXIT
  echo "ATTENTION : copie mise à part ($DEST/copie-a-verifier.tar.gz.garde). Les copies vérifiées précédentes sont conservées." >&2
  exit 0
fi
chmod 600 "$tmp"
mv "$tmp" "$DEST/$nom"
trap - EXIT
echo "Sauvegarde vérifiée : $DEST/$nom ($fichiers fichiers, $(du -h "$DEST/$nom" | cut -f1))."
# Rotation seulement après une copie vérifiée : on garde les 3 plus récentes, on efface les plus anciennes.
ls -1t /var/backups/aetherchord/donnees/*.tar.gz 2>/dev/null | tail -n +$((GARDER + 1)) | while IFS= read -r ancien; do
  case "$ancien" in
    /var/backups/aetherchord/donnees/*.tar.gz) rm -f -- "${ancien:?}"; echo "Ancienne copie effacée : $ancien" ;;
  esac
done
SAUVE
chmod 755 /usr/local/bin/aetherchord-sauvegarde

cat > /usr/local/bin/aetherchord-restaurer <<'RESTAURE'
#!/bin/bash
# Remet en place une copie des données des joueurs. Sans argument : liste les copies disponibles.
# Usage : aetherchord-restaurer NOM-DE-LA-COPIE.tar.gz
set -euo pipefail
DEST=/var/backups/aetherchord/donnees
SRC=/var/lib/aetherchord
if [ "$#" -ne 1 ]; then
  echo "Copies disponibles (la plus récente en premier) :"
  ls -1t "$DEST"/*.tar.gz 2>/dev/null | sed 's|.*/||' || true
  exit 0
fi
copie="$DEST/$(basename -- "$1")"
[ -f "$copie" ] || { echo "Copie introuvable : $copie" >&2; exit 1; }
gzip -t "$copie"
# L'état actuel est d'abord mis de côté : on peut toujours revenir en arrière.
/usr/local/bin/aetherchord-sauvegarde avant-restauration || echo "Attention : l'état actuel n'a pas pu être mis de côté." >&2
systemctl stop aetherchord
tar -C "$SRC" -xzf "$copie"
chown -R aetherchord:aetherchord "$SRC"
systemctl start aetherchord
echo "Données remises en place depuis $copie. Serveur relancé."
RESTAURE
chmod 755 /usr/local/bin/aetherchord-restaurer

cat > /usr/local/bin/aetherchord-version <<'VERSIONS'
#!/bin/bash
# Versions du jeu gardées sur le serveur. Sans argument : liste. Avec un nom : remet cette version en ligne
# et met la mise à jour automatique en pause (elle reprendrait sinon la version publiée dans les 5 minutes).
# Pour reprendre les mises à jour : systemctl start aetherchord-maj.timer
set -euo pipefail
V=/var/backups/aetherchord/versions
D=/opt/aetherchord/depot
if [ "$#" -ne 1 ]; then
  echo "Version en ligne : $(cat "$D/VERSION" 2>/dev/null || echo inconnue)"
  echo "Versions gardées (la plus récente en premier) :"
  ls -1t "$V" 2>/dev/null || true
  exit 0
fi
choix="$V/$(basename -- "$1")"
[ -f "$choix/aetherchord.pck" ] && [ -d "$choix/web" ] || { echo "Version introuvable ou incomplète : $choix" >&2; exit 1; }
/usr/local/bin/aetherchord-sauvegarde avant-retour || { echo "Retour annulé : les données n'ont pas pu être copiées." >&2; exit 1; }
systemctl stop aetherchord-maj.timer
install -m 644 "$choix/aetherchord.pck" "$D/aetherchord.pck.nouveau"
mv "$D/aetherchord.pck.nouveau" "$D/aetherchord.pck"
# La page web est remplacée par renommage (jamais de page à moitié copiée en ligne).
rm -rf -- /opt/aetherchord/depot/web.nouveau /opt/aetherchord/depot/web.remplace
cp -a "$choix/web" /opt/aetherchord/depot/web.nouveau
mv -T /opt/aetherchord/depot/web /opt/aetherchord/depot/web.remplace
mv -T /opt/aetherchord/depot/web.nouveau /opt/aetherchord/depot/web
rm -rf -- /opt/aetherchord/depot/web.remplace
[ -f "$choix/VERSION" ] && cp "$choix/VERSION" "$D/VERSION"
chmod -R a+rX "$D"
systemctl restart aetherchord
echo "Version $(cat "$D/VERSION" 2>/dev/null) remise en ligne. Mises à jour automatiques en pause."
VERSIONS
chmod 755 /usr/local/bin/aetherchord-version

cat > /usr/local/bin/aetherchord-maj <<'MAJ'
#!/bin/bash
# Mise à jour automatique : récupère la dernière version publiée et redémarre le jeu si elle a changé.
set -euo pipefail
D=/opt/aetherchord/depot
V=/var/backups/aetherchord/versions
avant=$(git -C "$D" rev-parse HEAD)
git -C "$D" fetch -q --depth 1 origin main
apres=$(git -C "$D" rev-parse origin/main)
if [ "$avant" != "$apres" ]; then
  # Rév. 140 — une NOUVELLE VERSION commence quand le numéro publié (fichier VERSION) change. Une version se publie
  # en plusieurs petits envois : seul le premier, celui qui change VERSION, déclenche la copie des données et la
  # mise de côté de la version qui s'en va (encore entière à ce moment-là). Les envois suivants ne font que se poser :
  # ni copies en rafale qui chasseraient les bonnes, ni « version gardée » à moitié mise à jour.
  numero=$(cat "$D/VERSION" 2>/dev/null || true)
  numero=$(printf '%s' "$numero" | tr -cd '0-9A-Za-z._-' | cut -c1-24)
  nouveau=$(git -C "$D" show origin/main:VERSION 2>/dev/null || true)
  nouveau=$(printf '%s' "$nouveau" | tr -cd '0-9A-Za-z._-' | cut -c1-24)
  if [ "$numero" != "$nouveau" ]; then
    # D'abord une copie vérifiée des données des joueurs. Sans elle, on ne touche à rien (l'ancienne version reste
    # en ligne, entière ; nouvel essai dans 5 minutes)… mais pas indéfiniment : si la copie échoue encore au
    # 12e essai (une heure), la mise à jour passe quand même — elle peut justement apporter la réparation, et un
    # serveur qui ne se met plus à jour ne se répare pas tout seul. Les copies précédentes restent en place.
    if /usr/local/bin/aetherchord-sauvegarde avant-maj; then
      rm -f -- /var/backups/aetherchord/.reports-maj
    else
      reports=$(cat /var/backups/aetherchord/.reports-maj 2>/dev/null || true)
      reports=$(printf '%s' "$reports" | tr -cd '0-9' | cut -c1-4)
      reports=$((10#${reports:-0} + 1))
      if [ "$reports" -lt 12 ]; then
        mkdir -p /var/backups/aetherchord
        printf '%s\n' "$reports" > /var/backups/aetherchord/.reports-maj
        echo "MISE À JOUR REPORTÉE ($reports/12) : la copie des données a échoué." >&2
        exit 1
      fi
      rm -f -- /var/backups/aetherchord/.reports-maj
      echo "MISE À JOUR SANS NOUVELLE COPIE DES DONNÉES : la copie échoue depuis une heure. Les copies précédentes sont conservées." >&2
    fi
    # Puis la version qui s'en va est mise de côté (3 gardées). Faute de place, on ne bloque pas la mise à jour.
    mkdir -p "$V"
    # Restes d'une copie interrompue (dossiers provisoires de ce script uniquement).
    rm -rf -- /var/backups/aetherchord/versions/.en-cours.*
    ancienne="v${numero:-inconnue}-$(printf '%s' "$avant" | cut -c1-8)"
    libre=$(df -Pk "$V" | awk 'NR==2 {print $4}')
    besoin=$(du -sk "$D/aetherchord.pck" "$D/web" 2>/dev/null | awk '{s+=$1} END {print s+0}')
    if [ -f "$D/aetherchord.pck" ] && [ -d "$D/web" ] && [ "$libre" -gt $((besoin + 1048576)) ]; then
      depot_tmp=$(mktemp -d /var/backups/aetherchord/versions/.en-cours.XXXXXX)
      if cp -a "$D/aetherchord.pck" "$D/web" "$depot_tmp/" && cp "$D/VERSION" "$D/installer.sh" "$depot_tmp/" 2>/dev/null; then
        if [ -e "$V/$ancienne" ]; then ancienne="$ancienne-$(date -u +%H%M%S)"; fi
        mv -T "$depot_tmp" "$V/$ancienne"
        touch "$V/$ancienne"
        echo "Version mise de côté : $ancienne"
        # On garde les 3 versions les plus récentes ; chaque nom effacé est contrôlé (dossier direct, jamais vide).
        ls -1t "$V" | tail -n +4 | while IFS= read -r vieux; do
          case "$vieux" in
            v[0-9A-Za-z]*)
              if [ -d "/var/backups/aetherchord/versions/${vieux:?}" ]; then
                rm -rf -- "/var/backups/aetherchord/versions/${vieux:?}"
                echo "Ancienne version effacée : $vieux"
              fi ;;
          esac
        done || true
      else
        rm -rf -- "${depot_tmp:?}"
        echo "Attention : la version $ancienne n'a pas pu être mise de côté." >&2
      fi
    else
      echo "Attention : pas assez de place pour garder la version $ancienne (mise à jour faite quand même)." >&2
    fi
  fi
  installateur_change=$(git -C "$D" diff --name-only "$avant" "$apres" -- installer.sh)
  git -C "$D" reset -q --hard origin/main
  chmod -R a+rX "$D"
  if [ -n "$installateur_change" ]; then
    bash "$D/installer.sh"
  else
    systemctl restart aetherchord
  fi
  echo "Mise à jour : $(cat "$D/VERSION" 2>/dev/null)"
  # Rév. 136 — place disque : on ne garde que la version en ligne (les anciennes s'accumulaient, ~200 Mo chacune).
  git -C "$D" reflog expire --expire=now --all || true
  git -C "$D" gc --prune=now -q || true
  apt-get clean || true
fi
MAJ
chmod 755 /usr/local/bin/aetherchord-maj

cat > /etc/systemd/system/aetherchord-maj.service <<UNIT
[Unit]
Description=Mise à jour du serveur Aetherchord
[Service]
Type=oneshot
ExecStart=/usr/local/bin/aetherchord-maj
UNIT
cat > /etc/systemd/system/aetherchord-maj.timer <<UNIT
[Unit]
Description=Vérifie les mises à jour d'Aetherchord toutes les 5 minutes
[Timer]
OnBootSec=2min
OnUnitActiveSec=5min
[Install]
WantedBy=timers.target
UNIT

# Rév. 140 — copie quotidienne des données des joueurs (rattrapée au démarrage si le serveur était éteint).
cat > /etc/systemd/system/aetherchord-sauvegarde.service <<UNIT
[Unit]
Description=Copie vérifiée des données des joueurs d'Aetherchord
[Service]
Type=oneshot
ExecStart=/usr/local/bin/aetherchord-sauvegarde quotidienne
UNIT
cat > /etc/systemd/system/aetherchord-sauvegarde.timer <<UNIT
[Unit]
Description=Copie quotidienne des données des joueurs d'Aetherchord
[Timer]
OnCalendar=*-*-* 03:40:00 UTC
RandomizedDelaySec=600
Persistent=true
[Install]
WantedBy=timers.target
UNIT

systemctl daemon-reload
# Avant de relancer le jeu avec une nouvelle version : une copie des données, si le serveur en a déjà.
/usr/local/bin/aetherchord-sauvegarde installation || echo "Attention : la copie des données avant relance a échoué (voir ci-dessus)."
systemctl enable -q --now aetherchord.service aetherchord-maj.timer aetherchord-sauvegarde.timer
systemctl restart aetherchord.service

dire "Page du jeu sécurisée (Caddy, certificat gratuit Let's Encrypt)"
if ! command -v caddy >/dev/null 2>&1; then
  curl -fsSL 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
  curl -fsSL 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' -o /etc/apt/sources.list.d/caddy-stable.list
  apt-get -o DPkg::Lock::Timeout=900 update -qq
  apt-get -o DPkg::Lock::Timeout=900 install -y -qq caddy >/dev/null
fi
IP_PUBLIQUE=$(hostname -I | tr ' ' '\n' | grep -m1 -E '^[0-9]+(\.[0-9]+){3}$')
# Nom du serveur (zone DNS OVH de castawayminer.com, entrée A « jeu » -> adresse du VPS, 15/12/2026) :
# certificat reconnu partout, plus d'avertissement dans les navigateurs. L'adresse en chiffres reste servie.
DOMAINE_JEU="jeu.castawayminer.com"
cat > /etc/caddy/Caddyfile <<CADDY
# Page du jeu et liaison sécurisée vers le serveur de jeu (géré par installer.sh)
$DOMAINE_JEU, $IP_PUBLIQUE {
	tls {
		issuer acme {
			profile shortlived
		}
	}
	encode zstd gzip
	handle /ws* {
		reverse_proxy 127.0.0.1:$PORT_JEU
	}
	handle {
		root * $BASE/depot/web
		file_server {
			precompressed br
		}
		header Cache-Control "no-cache"
	}
}
CADDY
caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile >/dev/null
systemctl enable -q caddy
systemctl reload caddy 2>/dev/null || systemctl restart caddy
echo "Adresse du jeu : https://$DOMAINE_JEU/ (ou https://$IP_PUBLIQUE/)"

dire "6/6 Pare-feu (SSH + web + jeu)"
ufw allow OpenSSH >/dev/null
ufw allow $PORT_JEU/tcp >/dev/null
ufw allow 80/tcp >/dev/null
ufw allow 443/tcp >/dev/null
ufw --force enable >/dev/null
ufw status | sed -n 1,8p

sleep 4
dire "RÉSULTAT"
if systemctl is-active --quiet aetherchord && journalctl -u aetherchord --since "-1min" --no-pager | grep -q SERVEUR_PRET; then
  echo "SERVEUR EN MARCHE sur le port $PORT_JEU."
  sleep 8
  if curl -fsS -o /dev/null "https://$IP_PUBLIQUE/"; then
    echo "PAGE DU JEU EN LIGNE : https://$IP_PUBLIQUE/"
  else
    echo "Page pas encore prête (certificat en cours). Réessaie le lien dans 1 minute : https://$IP_PUBLIQUE/"
    journalctl -u caddy --since "-3min" --no-pager | grep -iE "error|obtain|certificate" | tail -5
  fi
else
  echo "PROBLÈME : le serveur ne tourne pas. Envoie une capture de ceci à Claude :"
  systemctl status aetherchord --no-pager -l | tail -15
fi

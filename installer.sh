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

# Rév. 136 — dépannage à distance (le serveur de jeu ne répondait plus, 18/12/2026) : on libère la place disque
# que les mises à jour successives accumulent, on remet le service à zéro, et on dépose un rapport lisible par Claude
# (fichier à nom aléatoire, supprimé à la mise à jour suivante).
DIAG="$BASE/depot/web/diag-aa63b11b067d8bf8d5fde9c6.txt"
(
  set +e
  echo "== avant réparation $(date -u) =="
  df -h / /opt /var 2>&1; free -m; uptime
  systemctl status aetherchord --no-pager -l 2>&1 | tail -25
  journalctl -u aetherchord -n 80 --no-pager 2>&1 | grep -vE "ALSA|audio_driver" | tail -60
  journalctl -u aetherchord-maj -n 15 --no-pager 2>&1
  du -sh "$BASE/depot/.git" /var/lib/aetherchord /var/log/journal 2>&1
  ls -la /var/lib/aetherchord/.local/share/godot/app_userdata/*/ 2>&1 | head -20
  dmesg 2>/dev/null | grep -iE "oom|killed process" | tail -5
  echo "== réparation =="
  journalctl --vacuum-size=200M 2>&1 | tail -1
  apt-get clean 2>&1
  git -C "$BASE/depot" reflog expire --expire=now --all 2>&1
  git -C "$BASE/depot" gc --prune=now -q 2>&1
  du -sh "$BASE/depot/.git" 2>&1; df -h / 2>&1
  systemctl reset-failed aetherchord 2>&1
) > "$DIAG" 2>&1 || true
chmod 644 "$DIAG" 2>/dev/null || true
# Second relevé 2 min 30 après la remise en route (minuterie systemd indépendante de ce script).
systemd-run --quiet --on-active=150 --unit=aetherchord-diag-$$ /bin/bash -c "{ echo; echo '== après remise en route' \$(date -u) '=='; systemctl status aetherchord --no-pager -l | tail -15; journalctl -u aetherchord -n 40 --no-pager | grep -vE 'ALSA|audio_driver' | tail -30; ss -ltnp | grep 24567; } >> '$DIAG' 2>&1" 2>/dev/null || true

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
  git -C "$BASE/depot" fetch -q origin main && git -C "$BASE/depot" reset -q --hard origin/main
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

cat > /usr/local/bin/aetherchord-maj <<'MAJ'
#!/bin/bash
# Mise à jour automatique : récupère la dernière version publiée et redémarre le jeu si elle a changé.
set -euo pipefail
D=/opt/aetherchord/depot
avant=$(git -C "$D" rev-parse HEAD)
git -C "$D" fetch -q origin main
apres=$(git -C "$D" rev-parse origin/main)
if [ "$avant" != "$apres" ]; then
  installateur_change=$(git -C "$D" diff --name-only "$avant" "$apres" -- installer.sh)
  git -C "$D" reset -q --hard origin/main
  chmod -R a+rX "$D"
  if [ -n "$installateur_change" ]; then
    bash "$D/installer.sh"
  else
    systemctl restart aetherchord
  fi
  echo "Mise à jour : $(cat "$D/VERSION" 2>/dev/null)"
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

systemctl daemon-reload
systemctl enable -q --now aetherchord.service aetherchord-maj.timer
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
		file_server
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

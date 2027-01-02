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

# Rév. 148 — un script posé d'un bloc (fichier provisoire puis renommage). bash lit un script au fur et à mesure : écrire
# par-dessus aetherchord-maj pendant qu'il s'exécute (c'est lui qui relance cet installateur) lui ferait lire n'importe quoi.
poser() { chmod 755 "/usr/local/bin/.$1.nouveau"; mv -f "/usr/local/bin/.$1.nouveau" "/usr/local/bin/$1"; }

if [ "$(id -u)" -ne 0 ]; then echo "Lance ce script avec sudo."; exit 1; fi


dire "1/6 Paquets nécessaires"
export DEBIAN_FRONTEND=noninteractive
apt-get -o DPkg::Lock::Timeout=900 update -qq
apt-get -o DPkg::Lock::Timeout=900 install -y -qq python3 curl unzip git ufw ca-certificates gnupg debian-keyring debian-archive-keyring apt-transport-https >/dev/null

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
# Rév. 148 — toujours une copie des données AVANT de toucher au jeu (sauf si aetherchord-maj vient de la faire).
if [ -z "${AETHERCHORD_COPIE_FAITE:-}" ] && [ -d "$BASE/depot/.git" ] && [ -x /usr/local/bin/aetherchord-sauvegarde ]; then
  /usr/local/bin/aetherchord-sauvegarde installation || { echo "ARRÊT : les données des joueurs n'ont pas pu être copiées. Rien n'a été changé." >&2; exit 1; }
  AETHERCHORD_COPIE_FAITE=1
fi
if [ -d "$BASE/depot/.git" ]; then
  git -C "$BASE/depot" fetch -q --depth 1 origin main && git -C "$BASE/depot" reset -q --hard origin/main
else
  rm -rf "$BASE/depot"
  git clone -q --depth 1 "$DEPOT_URL" "$BASE/depot"
fi
chown -R root:root "$BASE"
chmod -R a+rX "$BASE"
# Livraison compressée : reconstruire le PCK vérifié, jamais lancer un gzip comme un PCK.
cat > /usr/local/bin/.aetherchord-preparer-pck.nouveau <<'PREPARER_PCK'
#!/usr/bin/env python3
"""Verify a compressed deployment in an isolated git worktree before shutdown."""
import gzip, hashlib, os, re, shutil, sys, tempfile
from pathlib import Path, PurePosixPath

BLOCK=1024*1024
MAX_PCK=512*BLOCK
MAX_TOTAL=2*1024*BLOCK
GZIP="aetherchord.pck.gz"
HASH="aetherchord.pck.sha256"
INV="RELEASE_SHA256SUMS"

def need(ok,message):
    if not ok: raise ValueError(message)
def digest(p):
    with p.open('rb') as f: return hashlib.file_digest(f,'sha256').hexdigest()
def valid(n):
    q=PurePosixPath(n)
    return not q.is_absolute() and q.as_posix()==n and '..' not in q.parts and '\\' not in n and (n in (GZIP,HASH,"VERSION") or n.startswith("web/"))
def prepare(root):
    root=root.resolve(strict=True)
    for n in (GZIP,HASH,INV,"VERSION"):
        p=root/n
        need(p.is_file() and not p.is_symlink(), "Metadonnée manquante ou lien")
    need((root/INV).stat().st_size<2*BLOCK,"Inventaire excessif")
    expected={}
    for line in (root/INV).read_text('ascii').splitlines():
        m=re.fullmatch(r'([0-9a-f]{64})  (.+)',line)
        need(m and valid(m[2]) and m[2] not in expected,"Inventaire invalide")
        expected[m[2]]=m[1]
    need(set((GZIP,HASH,"VERSION","web/index.html","web/index.js","web/colis/colis.json"))<=set(expected),"Fichiers essentiels manquants")
    need(re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+\n?',(root/'VERSION').read_text('ascii')) is not None,"Version invalide")
    web=root/'web'
    need(web.is_dir() and not web.is_symlink(),"Web absent")
    actual=set()
    for p in web.rglob('*'):
        need(not p.is_symlink() and (p.is_file() or p.is_dir()),"Lien ou fichier Web spécial")
        if p.is_file(): actual.add(p.relative_to(root).as_posix())
    need(set(expected)==actual|{GZIP,HASH,"VERSION"},"Inventaire non fermé")
    total=0
    for n,h in expected.items():
        p=root/n
        need(p.is_file() and not p.is_symlink() and p.resolve().is_relative_to(root),"Chemin non autorisé")
        total+=p.stat().st_size
        need(total<=MAX_TOTAL and digest(p)==h,"Empreinte invalide ou volume excessif")
    h=(root/HASH).read_text('ascii')
    m=re.fullmatch(r'([0-9a-f]{64})  aetherchord\.pck\n',h)
    need(m is not None,"Empreinte du PCK absente")
    need(shutil.disk_usage(root).free>=MAX_PCK+1024*BLOCK,"Espace libre insuffisant")
    # Ne remplace le PCK existant que lorsque l'ensemble des vérifications réussit.
    fd,tmp=tempfile.mkstemp(prefix=".aetherchord.pck-",dir=root)
    tmp=Path(tmp)
    try:
        n=0; d=hashlib.sha256()
        with os.fdopen(fd,"wb") as out,gzip.open(root/GZIP,"rb") as src:
            while c:=src.read(BLOCK):
                n+=len(c); need(n<=MAX_PCK,"PCK décompressé trop grand")
                if n==len(c): need(c[:4]==b"GDPC","PCK illisible")
                d.update(c); out.write(c)
            need(n>4 and d.hexdigest()==m[1],"PCK décompressé non conforme")
            out.flush(); os.fsync(out.fileno())
        os.chmod(tmp,0o644)
        os.replace(tmp,root/"aetherchord.pck")
        print(f"PCK et livraison vérifiés : {len(expected)} fichiers, {n} octets")
    finally:
        if tmp.exists(): tmp.unlink()

if __name__=="__main__":
    try: prepare(Path(sys.argv[1]))
    except (ValueError,OSError) as exc: sys.exit(f"PRÉPARATION REFUSÉE : {exc}")
PREPARER_PCK
poser aetherchord-preparer-pck
if [ -f "$BASE/depot/aetherchord.pck.gz" ]; then
  /usr/local/bin/aetherchord-preparer-pck "$BASE/depot"
fi
test -s "$BASE/depot/aetherchord.pck"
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
# Rév. 148 — Godot meurt sur le coup au signal d'arrêt, sans rien enregistrer : on le lui demande d'abord par un petit fichier.
ExecStartPre=-/bin/rm -f /var/lib/aetherchord/consigne /var/lib/aetherchord/consigne.vu /var/lib/aetherchord/consigne.pret
ExecStart=$BASE/bin/godot --headless --main-pack $BASE/depot/aetherchord.pck -- --server --port=$PORT_JEU --max-players=100 --rapport=1 --consigne=/var/lib/aetherchord/consigne
ExecStop=-/usr/local/bin/aetherchord-arret 0 service
TimeoutStopSec=90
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

# Rév. 148 — arrêt en douceur. Sans argument, ou 0 : enregistrer tout de suite. Avec un nombre de secondes : les joueurs
# connectés sont prévenus dans le jeu et voient le temps qu'il reste (personne en ligne : on n'attend pas). Rend la main
# quand tout est enregistré. Un serveur qui ne connaît pas la consigne (version ancienne, bloqué) ne retarde que de 15 s.
cat > /usr/local/bin/.aetherchord-arret.nouveau <<'ARRET'
#!/bin/bash
set -u
C=/var/lib/aetherchord/consigne
# Appelé par systemd quand le jeu s'est déjà fermé tout seul : il n'y a plus personne à qui parler.
if [ "${2:-}" = service ] && [ -z "${MAINPID:-}" ]; then exit 0; fi
# Fichiers écrits avec les droits du jeu, jamais ceux de l'administrateur (le dossier appartient au jeu).
if [ "$(id -u)" -eq 0 ]; then exec runuser -u aetherchord -- /usr/local/bin/aetherchord-arret "$@"; fi
duree=$(printf '%s' "${1:-0}" | tr -cd '0-9' | cut -c1-3)
duree=$((10#${duree:-0}))
[ -e "$C.pret" ] && exit 0
rm -f -- "$C.vu" "$C.en-cours"
printf '%s' "$duree" > "$C.en-cours" && mv -f -- "$C.en-cours" "$C" || { echo "Consigne impossible à écrire." >&2; exit 0; }
for _ in $(seq 30); do [ -e "$C.vu" ] && break; sleep 0.5; done
if [ ! -e "$C.vu" ]; then
  rm -f -- "$C"
  echo "Le serveur ne répond pas à la consigne d'arrêt : arrêt ordinaire." >&2
  exit 0
fi
for _ in $(seq $((duree * 2 + 60))); do [ -e "$C.pret" ] && break; sleep 0.5; done
case "$(cat "$C.pret" 2>/dev/null)" in
  ok) echo "Parties enregistrées, le serveur peut s'arrêter." ;;
  *) echo "ATTENTION : dernier enregistrement non confirmé (le précédent a moins d'une minute)." >&2 ;;
esac
exit 0
ARRET
poser aetherchord-arret

# Rév. 136 — journaux du système plafonnés à 300 Mo (les plus anciens sont effacés tout seuls).
mkdir -p /etc/systemd/journald.conf.d
printf '[Journal]\nSystemMaxUse=300M\n' > /etc/systemd/journald.conf.d/aetherchord.conf
systemctl restart systemd-journald || true

# Rév. 140 — sauvegardes (décision de Quentin, 22/12/2026) : on garde sur le serveur les 3 copies les plus
# récentes des données des joueurs ; les plus anciennes sont effacées toutes seules. Une copie n'efface jamais les
# anciennes tant qu'elle n'a pas été vérifiée. Rév. 148 : les versions précédentes du jeu restent, jusqu'à 8 Go.
mkdir -p /var/backups/aetherchord/donnees /var/backups/aetherchord/versions
chown -R root:root /var/backups/aetherchord
chmod -R go-rwx /var/backups/aetherchord

cat > /usr/local/bin/.aetherchord-sauvegarde.nouveau <<'SAUVE'
#!/bin/bash
# Copie vérifiée des données des joueurs. Usage : aetherchord-sauvegarde [motif]
# Garde les 3 copies valides les plus récentes dans /var/backups/aetherchord/donnees, plus une seule « retouche »
# (petit envoi sans changement de version : ces copies-là ne doivent pas chasser les bonnes).
# Motif « essai » : la copie est faite et vérifiée, puis effacée. Sert à savoir AVANT de déranger les joueurs si elle passera.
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
if [ "$code" -ne 0 ]; then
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
if [ "$verif" = douteuse ] && [ "$motif" = essai ]; then
  echo "SAUVEGARDE REFUSÉE : copie d'essai non valide." >&2
  exit 1
fi
if [ "$verif" = douteuse ] && [ "$motif" != essai ]; then
  # Un fichier de données est déjà abîmé sur le serveur : cette copie ne compte pas parmi les 3 bonnes et ne
  # chasse aucune d'elles. Elle est gardée à part (une seule, remplacée à chaque fois) pour pouvoir l'examiner.
  # On ne bloque pas la suite : une mise à jour peut justement apporter la réparation.
  chmod 600 "$tmp"
  mv "$tmp" "$DEST/copie-a-verifier.tar.gz.garde"
  trap - EXIT
  echo "ATTENTION : copie mise à part ($DEST/copie-a-verifier.tar.gz.garde). Les copies vérifiées précédentes sont conservées." >&2
  exit 1
fi
if [ "$motif" = essai ]; then
  echo "Copie d'essai réussie ($fichiers fichiers)."
  exit 0
fi
chmod 600 "$tmp"
mv "$tmp" "$DEST/$nom"
trap - EXIT
echo "Sauvegarde vérifiée : $DEST/$nom ($fichiers fichiers, $(du -h "$DEST/$nom" | cut -f1))."
# Rotation seulement après une copie vérifiée : on garde les 3 plus récentes, on efface les plus anciennes.
effacer_apres() {
  tail -n +$(($1 + 1)) | while IFS= read -r ancien; do
    case "$ancien" in
      /var/backups/aetherchord/donnees/*.tar.gz) rm -f -- "${ancien:?}"; echo "Ancienne copie effacée : $ancien" ;;
    esac
  done
}
{ ls -1t /var/backups/aetherchord/donnees/*.tar.gz 2>/dev/null | grep -v -- '-retouche\.tar\.gz$' || true; } | effacer_apres "$GARDER"
{ ls -1t /var/backups/aetherchord/donnees/*-retouche.tar.gz 2>/dev/null || true; } | effacer_apres 1
SAUVE
poser aetherchord-sauvegarde

cat > /usr/local/bin/.aetherchord-restaurer.nouveau <<'RESTAURE'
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
poser aetherchord-restaurer

cat > /usr/local/bin/.aetherchord-version.nouveau <<'VERSIONS'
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
poser aetherchord-version

cat > /usr/local/bin/.aetherchord-maj.nouveau <<'MAJ'
#!/bin/bash
# Mise à jour automatique : récupère la dernière version publiée et redémarre le jeu si elle a changé.
# Rév. 148 (décisions de Quentin, 28 et 30/12/2026) :
#  - les joueurs connectés sont prévenus 5 minutes avant, et leurs parties sont enregistrées avant l'arrêt ;
#  - jamais de mise à jour sans une copie vérifiée des données, même après plusieurs essais ;
#  - les anciennes versions restent ; à partir de 8 Go, les plus vieilles s'effacent jusqu'à libérer 2 Go.
set -euo pipefail
D=/opt/aetherchord/depot
V=/var/backups/aetherchord/versions
PAUSE=/var/backups/aetherchord/.maj-en-pause
PREAVIS=300
LIMITE_KO=$((8 * 1024 * 1024))
LIBERER_KO=$((2 * 1024 * 1024))
RESERVE_KO=1048576          # toujours 1 Go libre pour les données des joueurs

taille_versions() { du -sk "$V" 2>/dev/null | awk '{print $1+0}'; }
libre_ko() { df -Pk "$V" | awk 'NR==2 {print $4}'; }
# Efface la plus vieille version gardée. Jamais la dernière mise de côté : c'est elle qui permet de revenir en arrière.
effacer_la_plus_vieille() {
  local noms vieux
  noms=$(ls -1t "$V" | grep -E '^v[0-9A-Za-z]' || true)
  [ "$(printf '%s\n' "$noms" | grep -c .)" -gt 1 ] || return 1
  vieux=$(printf '%s\n' "$noms" | tail -n 1)
  [ -d "/var/backups/aetherchord/versions/${vieux:?}" ] || return 1
  rm -rf -- "/var/backups/aetherchord/versions/${vieux:?}"
  echo "Ancienne version effacée : $vieux"
}

mettre_de_cote() {
  local numero=$1 avant=$2 ancienne besoin depot_tmp but
  mkdir -p "$V"
  # Restes d'une copie interrompue (dossiers provisoires de ce script uniquement).
  rm -rf -- /var/backups/aetherchord/versions/.en-cours.*
  if [ ! -f "$D/aetherchord.pck" ] || [ ! -d "$D/web" ]; then return 1; fi
  ancienne="v${numero:-inconnue}-$(printf '%s' "$avant" | cut -c1-8)"
  if [ -e "$V/$ancienne" ]; then
    cmp -s "$D/aetherchord.pck" "$V/$ancienne/aetherchord.pck" &&
      diff -qr "$D/web" "$V/$ancienne/web" >/dev/null
    return $?
  fi
  besoin=$(du -sk "$D/aetherchord.pck" "$D/web" 2>/dev/null | awk '{s+=$1} END {print s+0}')
  # Disque trop plein : un disque plein empêcherait la copie des données, donc toute mise à jour. On fait de la place.
  while [ "$(libre_ko)" -le $((besoin + RESERVE_KO)) ]; do effacer_la_plus_vieille || break; done
  if [ "$(libre_ko)" -le $((besoin + RESERVE_KO)) ]; then
    echo "Mise à jour refusée : pas assez de place pour garder $ancienne." >&2
    return 1
  fi
  depot_tmp=$(mktemp -d /var/backups/aetherchord/versions/.en-cours.XXXXXX)
  if cp -a "$D/aetherchord.pck" "$D/web" "$depot_tmp/" && cp "$D/VERSION" "$D/installer.sh" "$depot_tmp/" 2>/dev/null &&
    cmp -s "$D/aetherchord.pck" "$depot_tmp/aetherchord.pck" &&
    diff -qr "$D/web" "$depot_tmp/web" >/dev/null; then
    mv -T "$depot_tmp" "$V/$ancienne"
    touch "$V/$ancienne"
    echo "Version mise de côté : $ancienne"
  else
    rm -rf -- "${depot_tmp:?}"
    echo "Mise à jour refusée : la version $ancienne n'a pas pu être vérifiée." >&2
    return 1
  fi
  if [ "$(taille_versions)" -ge "$LIMITE_KO" ]; then
    but=$(($(taille_versions) - LIBERER_KO))
    while [ "$(taille_versions)" -gt "$but" ]; do effacer_la_plus_vieille || break; done
  fi
}

propre() { tr -cd '0-9A-Za-z._-' | cut -c1-24; }

avant=$(git -C "$D" rev-parse HEAD)
git -C "$D" fetch -q --depth 1 origin main
apres=$(git -C "$D" rev-parse origin/main)
if [ "$avant" != "$apres" ]; then
  # Une copie a échoué alors que les joueurs avaient déjà été prévenus : on ne les dérange pas de nouveau avant une heure.
  if [ -n "$(find "$PAUSE" -mmin -60 2>/dev/null)" ]; then
    echo "MISE À JOUR EN PAUSE : la dernière copie des données a échoué il y a moins d'une heure." >&2
    exit 1
  fi
  numero=$(cat "$D/VERSION" 2>/dev/null | propre || true)
  nouveau=$(git -C "$D" show origin/main:VERSION 2>/dev/null | propre || true)
  motif=avant-maj
  [ "$numero" != "$nouveau" ] || motif=retouche
  # 0. Préparer et vérifier le prochain PCK et chaque fichier Web avant de déranger les joueurs.
  # Le dépôt actuel reste intact ; git archive sélectionne seulement les fichiers de livraison.
  temporaire=$(mktemp -d "$D/../.maj-preparation.XXXXXXXX")
  nettoyage() { rm -rf -- "${temporaire:?}"; }
  trap nettoyage EXIT
  if git -C "$D" cat-file -e "$apres:aetherchord.pck.gz" 2>/dev/null; then
    mkdir "$temporaire/livraison"
    git -C "$D" archive "$apres" web aetherchord.pck.gz aetherchord.pck.sha256 RELEASE_SHA256SUMS VERSION |
      tar -xf - -C "$temporaire/livraison"
    /usr/local/bin/aetherchord-preparer-pck "$temporaire/livraison" || {
      echo "MISE À JOUR REFUSÉE : livraison non conforme." >&2
      exit 1
    }
  else
    git -C "$D" cat-file -e "$apres:aetherchord.pck" || exit 1
  fi
  # Garder aussi le PCK présent hors Git si la version précédente était compressée.
  cp -a "$D/aetherchord.pck" "$temporaire/ancien.pck"
  cmp -s "$D/aetherchord.pck" "$temporaire/ancien.pck"
  # 1. La copie des données passera-t-elle ? Sinon rien ne bouge, personne n'est dérangé, nouvel essai dans 5 minutes.
  if ! /usr/local/bin/aetherchord-sauvegarde essai; then
    echo "MISE À JOUR REPORTÉE : la copie des données a échoué. Le jeu reste en ligne dans sa version actuelle." >&2
    exit 1
  fi
  # 2. La version qui s'en va est mise de côté (seulement quand le numéro change : une version se publie parfois en
  #    plusieurs petits envois, et seul le premier trouve encore l'ancienne entière).
  mettre_de_cote "$numero" "$avant" || {
    echo "MISE À JOUR REFUSÉE : retour arrière non disponible." >&2
    exit 1
  }
  # Les changements du programme d'installation sont une opération distincte, jamais mélangée à un passage gzip.
  installateur_change=$(git -C "$D" diff --name-only "$avant" "$apres" -- installer.sh)
  if [ -d "$temporaire/livraison" ] && [ -n "$installateur_change" ]; then
    echo "MISE À JOUR REFUSÉE : séparer installation de l'outil et livraison compressée." >&2
    exit 1
  fi
  # 3. Les joueurs sont prévenus, les parties enregistrées, le jeu s'arrête.
  if systemctl is-active -q aetherchord; then
    echo "Mise à jour ${numero:-?} -> ${nouveau:-?} : les joueurs sont prévenus."
    /usr/local/bin/aetherchord-arret "$PREAVIS"
  fi
  # Avant l'arrêt, une erreur doit relancer l'ancienne version, pas seulement la version en cours de copie.
  bascule=0
  secours() {
    code=$?
    trap - EXIT
    if [ "$bascule" -eq 1 ]; then
      systemctl stop aetherchord || true
      if git -C "$D" reset -q --hard "$avant" &&
        install -m 644 "$temporaire/ancien.pck" "$D/aetherchord.pck.nouveau" &&
        mv -f "$D/aetherchord.pck.nouveau" "$D/aetherchord.pck"; then
        echo "RETOUR AUTOMATIQUE : version $numero rétablie." >&2
      else
        echo "ERREUR CRITIQUE : restauration impossible ; copie conservée." >&2
        echo "$temporaire" >&2
        exit 1
      fi
      date -u > "$PAUSE" || true
    fi
    systemctl start aetherchord || true
    nettoyage
    exit "$code"
  }
  trap secours EXIT
  systemctl stop aetherchord
  # 4. La vraie copie, avec les toutes dernières actions. Sans elle, l'ancienne version repart telle quelle.
  if ! /usr/local/bin/aetherchord-sauvegarde "$motif"; then
    date -u > "$PAUSE" || true
    systemctl start aetherchord
    echo "MISE À JOUR ANNULÉE : la copie des données a échoué après l'arrêt. L'ancienne version est relancée." >&2
    exit 1
  fi
  rm -f -- /var/backups/aetherchord/.maj-en-pause /var/backups/aetherchord/.reports-maj
  # 5. Bascule sur le commit exact qui a été préparé, puis contrôle du VRAI nouveau service.
  bascule=1
  git -C "$D" reset -q --hard "$apres"
  if [ -d "$temporaire/livraison" ]; then
    install -m 644 "$temporaire/livraison/aetherchord.pck" "$D/aetherchord.pck.nouveau"
    mv -f "$D/aetherchord.pck.nouveau" "$D/aetherchord.pck"
    rm -f -- "$D/web/preparation-r34.json"
    diff -qr "$temporaire/livraison/web" "$D/web" >/dev/null
  fi
  chmod -R a+rX "$D"
  if [ -n "$installateur_change" ]; then
    AETHERCHORD_COPIE_FAITE=1 bash "$D/installer.sh"
  else
    systemctl start aetherchord
  fi
  pret=0
  for _ in $(seq 60); do
    invocation=$(systemctl show aetherchord -p InvocationID --value)
    if [ -n "$invocation" ] && systemctl is-active --quiet aetherchord &&
       journalctl "_SYSTEMD_INVOCATION_ID=$invocation" --no-pager | grep SERVEUR_PRET >/dev/null; then
      pret=1
      break
    fi
    sleep 2
  done
  [ "$pret" = 1 ] || { echo "Nouveau serveur non prêt." >&2; exit 1; }
  # Une négociation locale vérifie aussi que le port du jeu répond.
  python3 - <<'WS'
import base64, os, socket
key=base64.b64encode(os.urandom(16)).decode()
with socket.create_connection(("127.0.0.1",24567),timeout=5) as s:
    s.sendall((f"GET / HTTP/1.1\r\nHost: 127.0.0.1:24567\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: {key}\r\nSec-WebSocket-Version: 13\r\n\r\n").encode())
    if b" 101 " not in s.recv(4096): raise SystemExit("Négociation WebSocket refusée")
WS
  bascule=0
  trap nettoyage EXIT
  echo "Mise à jour : $(cat "$D/VERSION" 2>/dev/null)"
  # Rév. 136 — place disque : on ne garde que la version en ligne (les anciennes s'accumulaient, ~200 Mo chacune).
  git -C "$D" reflog expire --expire=now --all || true
  git -C "$D" gc --prune=now -q || true
  apt-get clean || true
fi
MAJ
poser aetherchord-maj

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
if [ -z "${AETHERCHORD_COPIE_FAITE:-}" ]; then
  /usr/local/bin/aetherchord-sauvegarde installation || { echo "ARRÊT : les données des joueurs n'ont pas pu être copiées. Le jeu n'est pas relancé." >&2; exit 1; }
fi
systemctl enable -q aetherchord.service
systemctl enable -q --now aetherchord-maj.timer aetherchord-sauvegarde.timer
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

# Témoin public de l'installation effective de l'outil de livraison, sans identifiant de machine ni données joueur.
# L'ancien Godot continue de servir 0.29.1 jusqu'à la deuxième étape de publication.
if [ "$(cat "$BASE/depot/VERSION" 2>/dev/null)" = "0.29.1" ] &&
  test -x /usr/local/bin/aetherchord-preparer-pck &&
  grep -q 'RETOUR AUTOMATIQUE' /usr/local/bin/aetherchord-maj &&
  systemctl is-active --quiet aetherchord; then
  _pret=0
  for _ in $(seq 30); do
    _inv=$(systemctl show aetherchord -p InvocationID --value)
    if [ -n "$_inv" ] && systemctl is-active --quiet aetherchord &&
       journalctl "_SYSTEMD_INVOCATION_ID=$_inv" --no-pager | grep SERVEUR_PRET >/dev/null; then
      _pret=1
      break
    fi
    sleep 2
  done
  if [ "$_pret" = 1 ]; then
    printf '%s\n' '{"preparation":"R34","ancienne_version":"0.29.1","outil_decompression":true,"serveur_pret":true}' > "$BASE/depot/web/.preparation-r34.nouveau"
    chmod 644 "$BASE/depot/web/.preparation-r34.nouveau"
    mv -f "$BASE/depot/web/.preparation-r34.nouveau" "$BASE/depot/web/preparation-r34.json"
  fi
fi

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


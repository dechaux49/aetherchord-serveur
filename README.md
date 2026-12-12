# AERION: Convergence — serveur de jeu

Ce dépôt contient **uniquement** le jeu déjà compilé (`aetherchord.pck`, et la page web dans `web/`) et le script qui installe le serveur sur un VPS Ubuntu.
Le code source du jeu n'est pas ici.

Installation (sur le VPS) :

    curl -fsSL https://raw.githubusercontent.com/dechaux49/aetherchord-serveur/main/installer.sh | sudo bash

Le serveur vérifie ce dépôt toutes les 5 minutes et se met à jour tout seul.

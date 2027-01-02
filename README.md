# AERION: Convergence — serveur de jeu

Ce dépôt contient **uniquement** le jeu déjà compilé (`aetherchord.pck`, et la page web dans `web/`) et le script qui installe le serveur sur un VPS Ubuntu.
Le code source du jeu n'est pas ici.

Installation (sur le VPS) :

    curl -fsSL https://raw.githubusercontent.com/dechaux49/aetherchord-serveur/main/installer.sh | sudo bash

Le serveur vérifie ce dépôt toutes les 5 minutes et se met à jour tout seul.

Depuis la v0.11.1, `aetherchord.pck` est le **paquet serveur allégé** (export « serveur dédié », images et maillages remplacés par des coquilles vides) : 26,7 Mo.

## Sauvegardes sur le serveur (depuis la v0.20.0)

Le serveur garde tout seul, dans `/var/backups/aetherchord/` :

- `donnees/` : les **3 copies vérifiées les plus récentes** des données des joueurs (une par jour vers 03 h 40 UTC, une avant chaque nouvelle version, une à l'installation). Les plus anciennes sont effacées, mais seulement après qu'une nouvelle copie a été vérifiée.
- `versions/` : les **3 versions précédentes du jeu** (paquet serveur, page web, installateur), mises de côté au moment où une nouvelle version arrive.

Commandes (sur le VPS, en administrateur) :

    aetherchord-sauvegarde            # fait une copie tout de suite
    aetherchord-restaurer             # liste les copies ; avec un nom de copie : la remet en place
    aetherchord-version               # liste les versions gardées ; avec un nom : la remet en ligne (et met les mises à jour en pause)
    systemctl start aetherchord-maj.timer   # reprend les mises à jour automatiques

**Règle de publication** : une nouvelle version commence quand le fichier `VERSION` change ; c'est ce changement qui déclenche la copie des données et la mise de côté de la version qui s'en va. La bonne façon de publier : envoyer les fichiers en plusieurs petits envois sur une **branche provisoire** (`publication-x.y.z`), puis avancer `main` d'un seul coup — le serveur reçoit alors la version entière en une fois, jamais une page à moitié mise à jour. À défaut (envois directs sur `main`), le **premier** envoi doit être celui qui change `VERSION`, et `installer.sh`, s'il change, part en dernier. Si la copie des données échoue, la mise à jour attend (nouvel essai toutes les 5 minutes) ; au bout d'une heure elle passe quand même, pour qu'un serveur en difficulté puisse toujours recevoir sa réparation.


v0.28.0 : protocole 18 — la Forêt d'Émeraude entière : ses villages, ses quêtes, La Canopée fendue, ses géants et sa musique ; caméra, manette, noms, ponts, nuit et sorts corrigés

v0.28.1 : protocole 18 — La retouche demandée par Quentin : les moutons ont leur vraie taille et ne restent plus coincés, les murs et la ruine sont finis, les escaliers se montent dans toutes les maisons du village et des hameaux, la caméra ne dessine plus la vallée à travers les murs des pièces, les hameaux sont meublés, 683 répliques d'Émeraude ont leur voix et leurs lèvres, les capes longues ne traversent plus le manteau, les lucioles restent dehors.

v0.29.0 : protocole 18 — les Marches de Fer : la région 3, sa ville Ferroc, les missions 16 et 17, treize quêtes, ses bêtes et ses boss ; six secrets d'Émeraude ; objets qui manquaient ; premiers pas plus doux

v0.29.1 : protocole 18 — Le passage du Col ne fige plus le jeu ; les bottes, coiffes et gants invisibles sont revenus ; les pièces des Marches se voient sur le héros ; l'arche de Ferroc mène quelque part ; musique des combats des Marches

v0.30.0 — Marches de Fer et Aube-Rive : mise à jour Web et serveur ; installateurs Android/Windows antérieurs conservés en attendant leur fabrication 0.30.0.

v0.27.0 (révision 147) : protocole 17 — maisons du bourg habitées (15 intérieurs, 4 boutiques), les bêtes ne suivent plus personne dans le village, objets entiers sur téléphone, intérieurs dessinés seulement de près, Émeraude chargée en trois morceaux, orage de jour lisible, rues dégagées, arène à trois plus courte, compte abîmé isolé sans arrêter le jeu. `web/colis/` garde aussi les morceaux de la v0.26.0 : un joueur entré avant la mise à jour finit de charger les siens. Ils seront retirés à la version suivante.

v0.26.0 (révision 146) : protocole 17 — **version de correction** : premiers passages et chargement d'Émeraude sans gros arrêts, 60 défauts sur 77 corrigés (caméra, gestes des héros, pattes des bêtes, sauvegardes, étals, sols, linges, noms, repère d'objectif, récompenses), maisons de pêcheurs ouvertes, avis de recherche de la semaine et mission de l'alarme réparés.

v0.25.0 (révision 145) : protocole 16 — **deuxième contrée : Émeraude** (relief de 2 km, deux passages depuis la Vallée, 10 nouvelles bêtes et créatures, Moulin des Deux Rives et Moulin englouti, Cité des Racines et ses 19 habitants, Soieries, Marais prismatique) ; deux missions de plus (99 étapes en tout) ; prologue jouable propre à chaque Légende ; village et falaises refaits, enfants, nouveaux habitants ; 26 quêtes secondaires récrites, contrats du village, avis de recherche, table des départs, carnet des premières fois ; bêtes qu'on apaise, compagnons, conduite d'animaux ; niveaux par contrée, 15 voies et 120 talents, objets à huit bonus ou plus, 18 pièces de panoplie ; garde-robe et teintures ; nuit lisible ; héros qui marchent vraiment en tirant ; fluidité (moitié moins de triangles, lointains en images, relief cuit d'avance, colis séparés pour les lieux éloignés). Émeraude voyage dans son propre colis (62 Mo), demandé seulement à l'approche du passage. Moteur livré déjà comprimé en Brotli (6,7 Mo au lieu de 9,7) : une directive dans le Caddyfile (`precompressed br`). Paquet serveur : 90,6 Mo.

v0.24.0 (révision 144) : protocole 15 — Réseau d'arches (voyage entre les relais), chambre, coffre, potager, un poste par métier d'artisan, quêtes secondaires données par les habitants ; histoire en 70 étapes, scènes filmées et répliques dites ; équipement visible sur les 35 corps, 25 sorts refaits ; pêche et nage animées, montures sellées, cheval à apprivoiser, deux géants des Marées, arène 1c1 et 3c3, sept secrets ; falaises, canyons et portes des Confins. Livraison par colis (72 Mo avant d'entrer au lieu de 121), images passées au format de la carte graphique sur l'appareil (mémoire vidéo ≈ 400 Mo au lieu de ≈ 1 080), serveur allégé (modèles réduits à leurs horloges). Paquet serveur : 74,1 Mo.

v0.23.0 (révision 143) : protocole 14 — 5 héroïnes et 25 apparences refaites à la qualité des cinq Légendes ; talents, Accords et états, 12 sorts par Légende, anneau de Convergence ; coffre, panoplies, commandes d'artisan, 18 métiers visibles (outils en main, arbre qui tombe et repousse, poisson à la prise) ; discussion filtrée, groupe, amis, guildes, gestes, arènes 1c1 ; voyage rapide, chambre et jardin, Preuves, Présages, contrats de la semaine, succès, montures ; « Les Cinq Voix » (20 musiques, sons, onze moments de l'histoire) et « Habitants v6 » (28 habitants, amitié, 450 répliques parlées) d'Opus ; corrections de l'essai au singe. Page web en 4 parts (278 Mo).

v0.22.0 (révision 142) : protocole 13 — héros refaits : squelette commun à doigts et bibliothèque de 179 mouvements partagée par tous les corps (gestes propres à chaque sort), 25 nouvelles apparences (6 corps par Légende) choisies à l'écran des Légendes, nom et médaillon accordés au corps choisi ; 7 sorts par Légende dont 3 en jeu au choix du joueur (appris aux niveaux 1, 2, 4, 6, 8, 10 et 12), effets de sorts peints (32 planches), Codex ; caméra fluide (ressorts, héros lissé entre deux pas de physique, réglages de caméra) ; interface v5 ; 20 anomalies de l'audit indépendant corrigées (A01 à A20) ; dans le navigateur, le jeu suit la cadence de l'écran. Paquet du navigateur : 227 Mo en 3 parts (137 Mo avant), paquet serveur 46,4 Mo. Les anciens clients sont refusés et doivent recharger la page.

v0.21.0 (révision 141) : protocole 11 — village sans herbe (pavés au centre, terre battue autour, fleurs regroupées en 12 massifs), murs et ombres du bourg regroupés (31 à 42 % d'appels de dessin en moins sur les vues du village, qualité téléphone), 17 lanternes et cours meublées avec 39 objets du lot Meshy, 12 objets à découvrir dans la vallée (ramassage validé par le serveur, page « Trouvailles » du Journal), erreurs de rendu corrigées (porte des Galeries, fer forgé, texte du ciel, bouton d'action, bouton Marché en portrait). Les anciens clients sont refusés et doivent recharger la page.

v0.20.0 (révision 140) : protocole 10 — histoire à preuves (53 étapes : le serveur vérifie forage, voile, observation, signal, bête calmée ou contournée), Marées au format de la Bible avec deux gardiens (Veilleur des Semences, Sentinelle du Premier Rayon), faune paisible (cerfs, renards, faucons, truites, moutons, hérons qui s'envolent), Caravansérail et intérieur de l'écurie, eaux vives (Canyon de la Cascade cachée et sa chute de 32 m, Marais des Résonances, petit pont de bois, ruisseau du plateau à la rivière) reportées sur la carte, refonte interne (phases 2 à 12). Navigateur : images allégées en mémoire (737 → 517 Mo mesurés), boucles sonores arrêtées hors de portée, garde-fou de définition rétabli sous 2 images par seconde, menu, carte, commerce et réglages qui suivent la rotation du téléphone. Serveur : sauvegardes automatiques (voir plus haut). Paquet serveur : 43.3 Mo.

v0.19.0 (révision 139) : protocole 7 — Vallée publique : trois événements dynamiques (crue des Murmures, convoi du Vieux Chêne, avertisseurs de l'aqueduc), expédition collective au tableau du village (relevés, atelier, mémoire), première Marée (pépinière, miroirs), onglet Vallée dans le journal ; cairns plus hauts sur les bosses et conduite de cuivre plus lisible ; matières Poly Haven (pierre claire, planches usées, bois brut). Paquet serveur : 42.6 Mo.

v0.18.0 (révisions 137 et 138) : protocole 6 — la vie ne remonte plus toute seule, signaux de combat (trace au sol, symboles garde/esquive, flèches hors champ, réglage A/B), posture des élites, hurlement coupé, charge du sanglier stoppée par un obstacle, loups qui marchent au pas et tournent autour du joueur, chute du Veilleur, carnet de terrain, contrats du jour, quête « Convergence », vie des habitants (horaires, souvenirs, échanges), repères de trajet (cairns, conduit, perche, filet), rivière réaliste avec grèves de galets et bois flotté, ombres d'arbres lointains précalculées. Paquet serveur : 42.6 Mo.
v0.17.0 (révision 136) : protocole 5 — Atelier des métiers d'artisan (forgeron, menuisier, tanneur, alchimiste, cuisinier : 20 recettes, 20 nouveaux objets), Bestiaire, icône de métier contextuelle, assise sur tabourets et lits, âtres refaits, pluie arrêtée sous les toits, rivière adoucie, chemins fondus, aqueduc assis dans le relief, chemin du sud éloigné de la berge, loups replacés hors de l'eau, menu en arrière-plan. Paquet serveur : 39.6 Mo.
v0.16.0 (révision 135) : protocole 5 — les 5 Légendes animées avec 83 mouvements réalistes (marche, course, attente, combos, coups lourds, sorts, esquives, blessures, mort), effets de sorts renforcés (éclair, ondes de choc, étincelles, débris, cercles runiques, secousse), catalyseur flottant de Selya. Paquet serveur : 39.6 Mo.

v0.15.0 (révisions 131 à 134) : protocole 5 — refonte visuelle : les 5 Légendes, 14 villageois, loup, cerf, sanglier, monstres, objets de récolte, décor, forge (enclume, râtelier d'armes), compagnons, drone d'Iko, salissures des maisons, icônes d'objets ; faune vivante, récolte en deux temps, marchés locaux, coups placés, menu réorganisé et carte de la Région 1. Paquet serveur : 39.1 Mo.

v0.14.0 (révisions 129 et 130) : protocole 5 — 8 créatures retravaillées (Loup gris et Cendré, Sanglier des Frênes, Veilleur de Semis, Cerf-Relais, Golem d'Arche, Scarabée, Sentinelle) et anguilles d'Aether, quêtes S19–S22, 31 planches d'effets de sorts, compétences actives en duel, étage visitable dans 18 maisons. Paquet serveur : 31.3 Mo.

v0.13.0 (révisions 127 et 128) : protocole 5 — bestiaire (Loup Cendré, Scarabées, Veilleurs), Galeries des Murmures et la Sentinelle (Rupture), Puits de cuivre, pêche, métiers, monture Arpenteur, duels, quêtes M11–M12 et S06–S18, 176 répliques de villageois. Paquet serveur : 30.1 Mo.

v0.12.0 (révisions 123 à 126) : protocole 4 — comptes de joueurs, économie (Sac, HDV, Bourse, marchands, échanges, épicerie, forgemagie, pods, paliers, quêtes libres), bouton « Signaler un bug » (texte + vocal + capture) relié à Sentry. Paquet serveur : 29.8 Mo.

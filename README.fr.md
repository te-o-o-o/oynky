<h1 align="center">oynky</h1>
<p align="center">Débusque les apps qui dévorent votre Mac en douce. Observe, ne tue jamais de son propre chef : un détective, pas un videur.</p>
<p align="center"><sub>v0.1.0 · Swift · macOS · MIT</sub></p>
<p align="center"><a href="#fonctionnalités">Fonctionnalités</a> · <a href="#installation">Installation</a> · <a href="#utilisation">Utilisation</a> · <a href="#développement">Développement</a> · <a href="README.md">English</a></p>

<p align="center">
  <img src="docs/panel.fr.png" width="406" alt="Le panneau d'oynky avec des données d'exemple : deux apps à surveiller, le CPU des apps tierces en courbe verte, Docker déplié avec sa courbe qui passe au vermillon, puis les apps qui tournent en permanence">
</p>

## Fonctionnalités

Le Moniteur d'activité dit combien. oynky dit qui, depuis quand, et si c'est normal.

- **Actives en arrière-plan** : une app que vous n'avez pas mise au premier plan depuis 30 minutes et qui occupe toujours le CPU.
- **Mémoire qui ne redescend pas** : une app dont la mémoire a grimpé heure après heure pendant 6 heures.
- **Signalées par macOS** : macOS écrit ses propres rapports quand un processus dépasse ses limites de CPU, de réveils ou d'écritures disque, dans un dossier que personne ne lit. oynky le lit.
- **Installées récemment** : les apps et services d'arrière-plan ajoutés ces 7 derniers jours, ce que chacun a consommé depuis, et les processus qu'il a laissés tourner pour de bon.
- **Des noms qui parlent** : sous chaque processus, ce qu'il fait, qui l'a fait et comment il démarre : `mediaanalysisd` devient « Analyse photos et vidéos · Apple », un helper « Google LLC · se lance toute seule ». Les programmes sans auteur disent plutôt d'où ils viennent : `node` devient « mcp-pdf-server · signée localement, sans auteur · Homebrew · lancée par Ghostty », une app « téléchargée avec Zen », un outil « dans un dossier temporaire · depuis ~/workspace/oynky ». Au survol : quand il tourne et si c'est normal.
- **Coût en batterie** : la part d'une charge complète prise par chaque app sur les dernières 24 heures, et les minutes de batterie qu'elle coûte une fois que le Mac a tourné sur batterie.
- **Notifications** : au plus une fois par jour et par constat, seulement quand il est nouveau, tous les nouveaux d'une minute en une seule. « Ignorer cette app » la fait taire pour de bon (annulable dans le panneau). Un clic ouvre le panneau.
- **Votre semaine** : chaque lundi, la semaine passée en quelques lignes : le CPU des apps tierces face à la semaine d'avant, les apps derrière, les nouvelles, celles en hausse, les installations et les rapports de macOS. Le panneau montre la semaine en cours.
- **Un panneau qui se lit, pas une liste à déchiffrer** : le nombre d'apps à surveiller et le CPU des apps tierces en une courbe sur la dernière heure, la journée ou la semaine (survolez-la pour n'importe quelle minute), puis chaque constat en une phrase, ce qui tourne en permanence sans se montrer (apps de la barre des menus, services, ce script oublié), puis les apps qui consomment le plus de CPU, d'énergie ou de mémoire en ce moment. Cliquez sur une ligne pour la déplier : ses processus selon ce qu'ils exécutent, et sa courbe passe au vermillon là où le problème a commencé. Clair ou sombre, comme votre Mac. Les helpers comptent avec leur app (les renderers de Chrome sont Chrome).
- **Discret et léger** : trois barres dans la barre des menus, sans couleur et à niveau quand tout va bien, vermillon et montantes quand quelque chose mérite un coup d'œil. Environ 0,1 % d'un cœur basse consommation, rien à régler.
- **Processus oubliés** : ceux dont le programme a quitté sans les fermer (les processus de calcul d'un script Python planté) sont listés à part, avec ce qu'ils exécutent, leur mémoire et leur dossier. **Nettoyer** leur demande de quitter, après confirmation.
- **Rien sans vous** : oynky lit ce que macOS suit déjà. Pas de root, pas de réseau, pas de helper ; il n'arrête rien de lui-même, et les seuls processus qu'il peut arrêter sont les oubliés, quand vous le confirmez. Chaque explication vient du Mac lui-même (signatures, services de lancement, pages de manuel) ou d'un petit glossaire écrit à la main.

**Pas encore** : l'icône de l'app.

## Installation

Téléchargez `oynky-macos-universal.dmg` depuis la [dernière version](https://github.com/te-o-o-o/oynky/releases/latest), ouvrez-le et glissez `oynky.app` sur Applications (un `.zip` de la même app est aussi disponible). macOS 14 ou plus récent, Apple Silicon et Intel ; elle n'a pas encore tourné sur un Mac Intel.

L'app n'est pas signée avec un Developer ID d'Apple : macOS la bloque au premier lancement et ne propose que **Terminé** ou **Placer dans la corbeille**. Choisissez **Terminé**, puis **Ouvrir quand même** dans Réglages Système → Confidentialité et sécurité. Ou lancez une fois `xattr -d com.apple.quarantine /Applications/oynky.app`.

Depuis les sources (outils en ligne de commande Xcode requis) :

```sh
git clone https://github.com/te-o-o-o/oynky && cd oynky
./bundle.sh
cp -R .build/oynky.app /Applications/
open /Applications/oynky.app
```

Cliquez sur l'icône, puis sur les réglages en bas du panneau, et choisissez **Ouvrir à la connexion** pour la lancer avec la session. macOS demande une fois si oynky peut envoyer des notifications.

## Utilisation

Cliquez sur l'icône : la courbe, les constats, la vue en direct, la semaine et la batterie. Panneau ouvert, tout se met à jour toutes les 2 secondes ; cliquez sur une ligne pour sa courbe et son détail. Dans le panneau, le CPU est une part du Mac entier.

`oynky --demo` ouvre le panneau avec des données d'exemple, sans rien mesurer ni écrire.

Le même binaire est un outil en ligne de commande :

```sh
alias oynky=/Applications/oynky.app/Contents/MacOS/oynky
oynky top                    # les 15 apps qui ont le plus consommé de CPU sur 5 s
oynky top --sort energy      # ou --sort memory
oynky top --interval 30 --limit 5
sudo oynky top               # inclut les démons système, qui appartiennent à d'autres utilisateurs
```

```
APP                                   CPU    ENERGY    MEMORY  PROCS
Zen                                 8.3 %      3 mW   7,52 GB     36
Ghostty                             4.6 %      4 mW  736,2 MB      1
Music                               2.9 %      2 mW  980,4 MB      1
```

Le CPU est un pourcentage d'un cœur, comme `top` : 250 % veut dire deux cœurs et demi occupés.

L'historique est dans `~/Library/Application Support/oynky/`, un fichier par jour séparé par tabulations, 14 jours gardés.

## Développement

```sh
swift test
swift run oynky              # l'app de la barre des menus
swift run oynky top          # la commande
```

`OynkyCore` échantillonne les processus, garde l'historique et porte les règles, sans interface ; la cible `oynky` est l'app de la barre des menus et la commande, de fines couches dessus. Décisions et pièges dans [docs/notes.fr.md](docs/notes.fr.md).

## Licence

[MIT](LICENSE)

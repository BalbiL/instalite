# Instalite

Application iOS personnelle (wrapper `SwiftUI` + `WKWebView`) autour d'Instagram Web, avec injection JS/CSS personnalisée pour supprimer les **Reels** et le scroll infini tout en conservant le reste d'Instagram (Feed, Stories, DM, Profils).

## Fonctionnalités

- **Blocage double couche (Swift + JS/CSS)** :
  - Masque l'onglet Reels de la barre de navigation et la section Reels des profils.
  - Bloque et redirige toute navigation vers `/reels/`.
  - **Autorise la lecture d'un Reel unique reçu en DM** (`/reel/<id>/`), mais empêche le scroll vers un autre Reel.
  - Masque les bannières incitant à ouvrir l'application Instagram officielle.
- **Anti-tentation** : aucun toggle dans l'interface pour réactiver les Reels.
- **Panneau utilitaire discret** : secoue l'iPhone pour afficher la version active du script, forcer la mise à jour depuis GitHub, recharger la page ou vider le cache.
- **Mises à jour à chaud** : l'app charge automatiquement la dernière version de `scripts/instalite.css` et `scripts/instalite.js` depuis ton miroir GitHub public (avec fallback embarqué dans l'IPA).

---

## 1. Configurer Gitea + Push Mirror vers GitHub

1. Crée un repo `instalite` sur ton instance **Gitea**.
2. Crée un repo **public** `instalite` sur **GitHub** (les minutes macOS GitHub Actions sont gratuites et illimitées sur les repos publics, et les fichiers `raw.githubusercontent.com` sont accessibles sans token).
3. Dans Gitea, va dans **Paramètres du dépôt → Dépôt → Paramètres de miroir → Ajouter un miroir push** :
   - **URL distante** : `https://github.com/<TON_USER_GITHUB>/instalite.git`
   - **Nom d'utilisateur** : `<TON_USER_GITHUB>`
   - **Mot de passe** : un Personal Access Token GitHub (scope `repo` + `workflow`)
   - Active **Synchroniser lors des commits**.
4. Depuis ce dossier sous Linux, pousse le code vers Gitea :

```bash
git remote add origin https://<TON_GITEA>/<TON_USER>/instalite.git
git push -u origin main
```

5. Pour générer et publier ta première Release téléchargeable directement sur iPhone :

```bash
git tag v1.0.0
git push origin v1.0.0
```

GitHub Actions va compiler `Instalite.ipa` sur `macos-15`, configurer automatiquement l'URL `raw.githubusercontent.com/<TON_USER_GITHUB>/instalite/main/scripts` dans `Info.plist`, et attacher `Instalite.ipa` à la Release `v1.0.0`.

---

## 2. Installer Instalite sur iPhone via SideStore (sans Mac)

> Documentation officielle : [docs.sidestore.io](https://docs.sidestore.io)

### Première installation (une seule fois)
1. **Activer le Mode Développeur sur iPhone** : `Réglages → Confidentialité et sécurité → Mode développeur` (apparaît après le premier branchement USB avec un outil de sideloading).
2. **Installer SideStore sur l'iPhone** depuis Linux (via `AltServer-Linux` ou `ideviceinstaller` + `JitterbugPair` pour générer le fichier de pairing `.mobiledevicepairing`).
3. **Configurer le VPN local** (ex: **StosVPN** sur l'App Store ou **WireGuard** avec la config SideStore) : ce VPN local permet à SideStore de signer les apps directement sur l'iPhone sans ordinateur.
4. **Installer `Instalite.ipa`** :
   - Sur ton iPhone, ouvre Safari et télécharge `Instalite.ipa` depuis la page **Releases** de ton repo GitHub.
   - Active le VPN local, ouvre **SideStore → Mes Apps → `+`**, sélectionne `Instalite.ipa` et signe-le avec ton compte Apple gratuit.

### Automatiser le renouvellement des 7 jours (Raccourcis iOS)
Avec un compte Apple gratuit, la signature expire au bout de 7 jours. Pour ne plus jamais y penser :
1. Ouvre l'app **Raccourcis (Shortcuts)** sur iPhone → onglet **Automatisation** → `+`.
2. Choisis un déclencheur simple, par exemple : **Lorsque l'iPhone est branché sur secteur** (ou tous les 3 jours à 03h00).
3. Ajoute les actions :
   - Activer le VPN local (StosVPN / WireGuard)
   - **Refresh All Apps** (action fournie par SideStore)
   - Désactiver le VPN local
4. Coche **Exécuter immédiatement** (sans confirmation).

---

## 3. Mettre à jour les filtres JS/CSS depuis Linux (sans recompiler l'IPA)

Quand Instagram modifie son interface :
1. Modifie `scripts/instalite.css` et/ou `scripts/instalite.js` (pense à incrémenter `// @version 1.0.x` en haut de `instalite.js`).
2. Teste rapidement dans Chrome/Chromium sous Linux : ouvre `https://www.instagram.com/` en mode DevTools mobile (émulation iPhone) et colle `scripts/instalite.js` dans la console.
3. Commit et push sur Gitea :
   ```bash
   git add scripts/
   git commit -m "fix: update Reels selector"
   git push
   ```
4. Le Push Mirror met à jour GitHub en quelques secondes (sans déclencher de build macOS inutile).
5. Sur ton iPhone, **secoue l'iPhone** dans Instalite → **Mettre à jour les scripts depuis GitHub** (ou relance simplement l'app).

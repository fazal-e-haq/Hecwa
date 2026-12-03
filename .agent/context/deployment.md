# Build & Deployment Reference

GCP / Firebase Project ID: **`hecwa-ai`** (`us-central1`).

---

## 1. Local Quality Gates (Run Before Every Release)
```powershell
flutter analyze
flutter test
cd functions; npm test
```

## 2. Flutter Web (Firebase Hosting / PWA)
```powershell
flutter build web --release
npx -y firebase-tools@latest deploy --only hosting --project hecwa-ai --non-interactive
```

## 3. Android Release Build
```powershell
flutter build apk --release
# Or Play Store App Bundle:
flutter build appbundle --release
```

## 4. Cloud Functions & Firestore Security Rules
```powershell
cd functions; npm run build
cd ..
npx -y firebase-tools@latest deploy --only functions,firestore:rules --project hecwa-ai --non-interactive
```

## 5. Required GCP APIs on `hecwa-ai`
- Vertex AI API (`aiplatform.googleapis.com`)
- Cloud Functions API (`cloudfunctions.googleapis.com`) & Cloud Run (`run.googleapis.com`)
- Cloud Firestore API (`firestore.googleapis.com`) & Firebase Storage
- Google Places API (optional; `PlacesService` degrades cleanly to Google Maps search URLs when offline or unconfigured)

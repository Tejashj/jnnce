import { getApps, initializeApp } from "firebase/app";
import { collection, getFirestore, onSnapshot } from "firebase/firestore";

export function isFirebaseClientConfigured(): boolean {
  return Boolean(
    process.env.NEXT_PUBLIC_FIREBASE_API_KEY?.trim() &&
      process.env.NEXT_PUBLIC_FIREBASE_PROJECT_ID?.trim()
  );
}

/**
 * Subscribe to real-time Firestore `live_leads` and `live_alerts` collections
 * when `NEXT_PUBLIC_FIREBASE_*` environment variables are configured.
 * Falls back cleanly to a 15-second REST polling interval when running locally.
 */
export function subscribeToLiveFeed(onUpdate: () => void): () => void {
  const apiKey = process.env.NEXT_PUBLIC_FIREBASE_API_KEY?.trim();
  const projectId = process.env.NEXT_PUBLIC_FIREBASE_PROJECT_ID?.trim();

  if (!apiKey || !projectId) {
    const timer = setInterval(() => onUpdate(), 15000);
    return () => clearInterval(timer);
  }

  try {
    const app =
      getApps().length > 0
        ? getApps()[0]
        : initializeApp({
            apiKey,
            authDomain: process.env.NEXT_PUBLIC_FIREBASE_AUTH_DOMAIN,
            projectId,
            storageBucket: process.env.NEXT_PUBLIC_FIREBASE_STORAGE_BUCKET,
            messagingSenderId: process.env.NEXT_PUBLIC_FIREBASE_MESSAGING_SENDER_ID,
            appId: process.env.NEXT_PUBLIC_FIREBASE_APP_ID,
          });
    const db = getFirestore(app);
    let initialLeads = true;
    let initialAlerts = true;

    const unsubLeads = onSnapshot(collection(db, "live_leads"), () => {
      if (initialLeads) {
        initialLeads = false;
        return;
      }
      onUpdate();
    });
    const unsubAlerts = onSnapshot(collection(db, "live_alerts"), () => {
      if (initialAlerts) {
        initialAlerts = false;
        return;
      }
      onUpdate();
    });
    return () => {
      unsubLeads();
      unsubAlerts();
    };
  } catch {
    const timer = setInterval(() => onUpdate(), 15000);
    return () => clearInterval(timer);
  }
}

-- Patient scoped educational nutrition preferences; this stores preferences,
-- not a clinical prescription or a second recommendation engine.
BEGIN;
CREATE TABLE IF NOT EXISTS public.nutrition_preferences (
    patient_id TEXT PRIMARY KEY REFERENCES public.patients(id) ON DELETE CASCADE,
    budget_category TEXT,
    daily_budget_inr NUMERIC(10,2),
    budget_period TEXT NOT NULL DEFAULT 'daily',
    dietary_pattern TEXT NOT NULL CHECK (dietary_pattern IN ('vegetarian','nonVegetarian','vegan','other')),
    allergies TEXT NOT NULL DEFAULT '',
    restrictions TEXT NOT NULL DEFAULT '',
    foods_to_avoid TEXT NOT NULL DEFAULT '',
    preferred_language TEXT NOT NULL DEFAULT 'English',
    food_preferences TEXT NOT NULL DEFAULT '[]',
    locally_available_foods TEXT NOT NULL DEFAULT '[]',
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
ALTER TABLE public.nutrition_preferences ENABLE ROW LEVEL SECURITY;
COMMIT;
Update only the Data Synchronization status detection in the Flutter application.

Requirements:

1. Show **Offline** when the device has no internet connectivity.
2. Show **Backend unavailable** when the device has internet connectivity but the configured backend cannot be reached.
3. Show **Online / Connected** when both internet and backend are available.
4. Update the status automatically when connectivity changes.
5. Keep the existing manual refresh and Sync Now functionality.
6. Do not change the existing synchronization queue, database, patient records, ANC records, or offline storage logic.
7. Do not treat a successful Wi-Fi connection alone as proof of internet access. Verify actual internet connectivity.
8. Add tests for all three states and connectivity transitions.

Before editing, inspect the existing connectivity and synchronization status implementation. Make only the necessary changes.